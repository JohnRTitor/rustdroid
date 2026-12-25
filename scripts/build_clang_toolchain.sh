#!/usr/bin/env bash
# ==============================================================================
# RustDroid Android Clang Toolchain Build & Release Automation Script
#
# Assembles an aarch64-linux-android Clang/LLVM toolchain from the Termux
# package repository and turns it into a publishable release payload that the
# RustDroid mobile app can download:
#   - clang / clang++ / cc / c++ compilers and the LLVM tools (llvm-*)
#   - lld / ld.lld linkers
#   - LLVM & libc++ runtime libraries plus the clang resource headers
#   - optional Rust components (rustc, cargo, rust-analyzer, clippy, rustfmt)
#
# Every produced archive stores its paths relative to the sysroot root
# (bin/clang, lib/..., etc/tls/cert.pem) because the app installer extracts the
# archive into <files>/toolchain and expects "bin/" at the root.
#
# Usage:
#   ./scripts/build_clang_toolchain.sh [COMMAND] [OPTIONS]
#
# Commands:
#   fetch      Download & unpack the Termux aarch64 packages into a staging tree
#   package    Normalize the staging tree and emit the release ZIP archives
#   manifest   Write toolchain-release.json and SHA256SUMS into the output dir
#   all        fetch + package + manifest (default)
# ==============================================================================

set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BUILD_DIR="${WORKSPACE_ROOT}/build/toolchain_build"
OUTPUT_DIR="${WORKSPACE_ROOT}/build/toolchain_release"
TERMUX_REPO_URL="https://packages.termux.dev/apt/termux-main"
TARGET_TRIPLE="aarch64-linux-android"
ANDROID_API=24
RELEASE_NAME="RustDroid Android Clang Toolchain"
DEFAULT_VERSION="0.0.0-dev"
MANIFEST_NAME="toolchain-release.json"
CHECKSUM_NAME="SHA256SUMS"
ZIP_COMPRESSION="-9"

VERSION="${DEFAULT_VERSION}"
TAG=""
PUBLISHED_AT=""
WITH_RUST=0

# Filled by clang_zip_entries() with the archive payload of the clang package.
ZIP_ENTRIES=()
# Filled by materialize_rust_dylibs() with the Rust shared libraries.
RUST_DYLIBS=()
# Filled by package_release() with the archives produced by the current run.
PACKAGED_ARCHIVES=()

# "read -N" is only available from bash 4.1 on: the ELF detection uses it to
# read the magic bytes without forking a helper process.
BASH_READ_N_SUPPORTED=0
if [ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 1 ]; }; then
    BASH_READ_N_SUPPORTED=1
fi

# Cached result of the "tar" capability probe.
TAR_HARDENING_STATE="unknown"

# Packages that must be resolvable; a missing one aborts the build.
ESSENTIAL_PACKAGES=("clang" "lld")
# Toolchain packages that are downloaded when they exist in the repository.
CLANG_PACKAGES=(
    "clang"
    "lld"
    "llvm"
    "libllvm"
    "libc++"
    "binutils"
    "zlib"
    "zstd"
    "openssl"
    "ca-certificates"
    "libandroid-execinfo"
    "libffi"
    "libiconv"
    "libxml2"
)
# Rust components, only fetched with --with-rust.
RUST_PACKAGES=(
    "rust"
    "rust-std-aarch64-linux-android"
    "rust-analyzer"
)

# Terminal styling
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

log_info() { echo -e "${BLUE}${BOLD}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}${BOLD}[SUCCESS]${NC} $*"; }
log_warn() { echo -e "${YELLOW}${BOLD}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}${BOLD}[ERROR]${NC} $*" >&2; }

usage() {
    cat <<EOF
Usage: $0 [COMMAND] [OPTIONS]

Commands:
  fetch      Download & unpack the Termux aarch64 packages into a staging tree
  package    Normalize the staging tree and emit the release ZIP archives
  manifest   Write ${MANIFEST_NAME} and ${CHECKSUM_NAME} into the output directory
  all        fetch + package + manifest (default)

Options:
  --with-rust          Also fetch and package the Rust toolchain components
  --output-dir DIR     Directory receiving the archives, manifest and checksums
                       (default: ${OUTPUT_DIR})
  --work-dir DIR       Directory used for downloads and staging
                       (default: ${BUILD_DIR})
  --version VERSION    Release version recorded in the manifest
                       (default: ${DEFAULT_VERSION})
  --tag TAG            Release tag recorded in the manifest
                       (default: clang-toolchain-v<version>)
  --published-at ISO   Publication timestamp in ISO-8601 (default: current UTC time)
  --repo-url URL       Termux package repository base URL
                       (default: ${TERMUX_REPO_URL})
  -h, --help           Show this help
EOF
}

# ------------------------------------------------------------------------------
# GENERIC HELPERS
# ------------------------------------------------------------------------------

# Join the given arguments with ", " (IFS is restricted to newline/tab).
join_by_comma() {
    local result=""
    local item
    for item in "$@"; do
        if [ -z "${result}" ]; then
            result="${item}"
        else
            result="${result}, ${item}"
        fi
    done
    printf '%s' "${result}"
}

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        log_error "Required command not found: $1"
        exit 1
    fi
}

is_essential_package() {
    local pkg="$1"
    local essential
    for essential in "${ESSENTIAL_PACKAGES[@]}"; do
        if [ "${essential}" = "${pkg}" ]; then
            return 0
        fi
    done
    return 1
}

# Detect an ELF binary by reading its magic bytes: the "file" utility would
# fork one process per inspected file.
is_elf_file() {
    local target="$1"
    local magic=""
    local hex=""
    [ -f "${target}" ] || return 1
    if [ "${BASH_READ_N_SUPPORTED}" -eq 1 ]; then
        IFS= read -r -N 4 magic < "${target}" 2>/dev/null || true
        if [ "${magic}" = $'\x7fELF' ]; then
            return 0
        fi
        return 1
    fi
    hex="$(od -An -N4 -tx1 "${target}" 2>/dev/null | tr -d ' \n')"
    [ "${hex}" = "7f454c46" ]
}

# Print the size of a file in bytes.
file_size() {
    local path="$1"
    local size
    size="$(wc -c < "${path}")"
    printf '%s' "${size//[[:space:]]/}"
}

# Print the SHA-256 digest of a file.
sha256_of_file() {
    local path="$1"
    local output=""
    if command -v sha256sum >/dev/null 2>&1; then
        output="$(sha256sum "${path}")"
    elif command -v shasum >/dev/null 2>&1; then
        output="$(shasum -a 256 "${path}")"
    elif command -v python3 >/dev/null 2>&1; then
        output="$(python3 - "${path}" <<'PYTHON'
import hashlib
import sys

digest = hashlib.sha256()
with open(sys.argv[1], "rb") as handle:
    for chunk in iter(lambda: handle.read(1024 * 1024), b""):
        digest.update(chunk)
print(digest.hexdigest())
PYTHON
)"
    else
        log_error "No SHA-256 implementation available (install coreutils or python3)."
        exit 1
    fi
    printf '%s' "${output%% *}"
}

# True when the local tar understands the hardening flags. GNU tar does; the
# capability is probed once and then cached.
tar_supports_hardening() {
    if [ "${TAR_HARDENING_STATE}" = "unknown" ]; then
        if tar --no-same-owner --no-same-permissions --version >/dev/null 2>&1; then
            TAR_HARDENING_STATE="yes"
        else
            TAR_HARDENING_STATE="no"
        fi
    fi
    [ "${TAR_HARDENING_STATE}" = "yes" ]
}

# Turn a relative path into an absolute one (the directory may not exist yet).
absolute_path() {
    case "$1" in
        /*) printf '%s' "$1" ;;
        *) printf '%s/%s' "$(pwd)" "$1" ;;
    esac
}

# Check the host prerequisites needed by every command.
check_prerequisites() {
    local missing=()
    local cmd
    for cmd in curl ar tar gzip; do
        if ! command -v "${cmd}" >/dev/null 2>&1; then
            missing+=("${cmd}")
        fi
    done
    if [ ${#missing[@]} -gt 0 ]; then
        log_error "Missing required build tools: $(join_by_comma "${missing[@]}")"
        exit 1
    fi
    if ! command -v zip >/dev/null 2>&1 && ! command -v python3 >/dev/null 2>&1; then
        log_error "Either 'zip' or 'python3' is required to create the release archives."
        exit 1
    fi
    # The downloaded packages are verified against the digests of the index.
    if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1 \
        && ! command -v python3 >/dev/null 2>&1; then
        log_error "A SHA-256 implementation is required to verify the downloaded packages (install coreutils or python3)."
        exit 1
    fi
}

# ------------------------------------------------------------------------------
# 1. FETCH THE TERMUX AARCH64 PACKAGES
# ------------------------------------------------------------------------------

# Download (or reuse) the package index of the Termux repository.
fetch_package_index() {
    local index_gz="${BUILD_DIR}/Packages.gz"
    local index="${BUILD_DIR}/Packages"
    log_info "Fetching package index from ${TERMUX_REPO_URL} ..."
    if curl -fsSL --retry 3 "${TERMUX_REPO_URL}/dists/stable/main/binary-aarch64/Packages.gz" -o "${index_gz}.part"; then
        mv -f "${index_gz}.part" "${index_gz}"
        gzip -dc "${index_gz}" > "${index}"
    elif [ -s "${index}" ]; then
        log_warn "Could not refresh the package index; falling back to the cached copy."
        rm -f "${index_gz}.part"
    else
        log_error "Could not download the Termux package index and no cached copy is available."
        rm -f "${index_gz}.part"
        exit 1
    fi
}

# Print the pool path, the SHA-256 digest and the size of a package.
# The three values are separated by "|" so that a missing digest never shifts
# the other fields. Nothing is printed when the package is absent.
# Uses only POSIX awk features so it also works with mawk on the CI runners.
# The parser is shared with scripts/build_android_toolchain.sh: both scripts
# have to resolve a package to the same pool path, digest and size.
resolve_package_metadata() {
    local pkg="$1"
    awk -v p="${pkg}" '
        function trim(value) {
            sub(/^[[:space:]]+/, "", value)
            sub(/[[:space:]]+$/, "", value)
            return value
        }
        function emit() {
            if (!emitted && pkgname == p && filename != "") {
                emitted = 1
                printf "%s|%s|%s\n", filename, sha256, size
            }
        }
        /^Package:/ {
            emit()
            pkgname = $0
            sub(/^Package:[[:space:]]*/, "", pkgname)
            pkgname = trim(pkgname)
            filename = ""
            sha256 = ""
            size = ""
            next
        }
        /^Filename:/ {
            if (pkgname == p && filename == "") {
                filename = $0
                sub(/^Filename:[[:space:]]*/, "", filename)
                filename = trim(filename)
            }
            next
        }
        /^SHA256:/ {
            if (pkgname == p && sha256 == "") {
                sha256 = $0
                sub(/^SHA256:[[:space:]]*/, "", sha256)
                sha256 = trim(sha256)
            }
            next
        }
        /^Size:/ {
            if (pkgname == p && size == "") {
                size = $0
                sub(/^Size:[[:space:]]*/, "", size)
                size = trim(size)
            }
            next
        }
        END { emit() }
    ' "${BUILD_DIR}/Packages"
}

# Print the pool path of a package, or nothing when the package is absent.
resolve_package_path() {
    local metadata
    metadata="$(resolve_package_metadata "$1")"
    [ -n "${metadata}" ] || return 0
    printf '%s' "${metadata%%|*}"
}

# Verify a downloaded package against the digests published in the repository
# index: a corrupted or tampered package must never reach the build tree.
verify_package_digest() {
    local pkg="$1"
    local deb_file="$2"
    local expected_sha256="$3"
    local expected_size="$4"

    # A package without a published digest cannot be verified at all: the
    # build is aborted instead of shipping an unverified package.
    if [ -z "${expected_sha256}" ]; then
        log_error "The repository index does not publish a SHA-256 digest for ${pkg}: the package cannot be verified and the build is aborted."
        exit 1
    fi

    if [ -n "${expected_size}" ]; then
        local actual_size
        actual_size="$(file_size "${deb_file}")"
        if [ "${actual_size}" != "${expected_size}" ]; then
            log_error "Size mismatch for ${pkg} (${deb_file}): the index announces ${expected_size} bytes, the file has ${actual_size} bytes."
            exit 1
        fi
    fi

    local actual_sha256
    actual_sha256="$(sha256_of_file "${deb_file}")"
    if [ "${actual_sha256}" != "${expected_sha256}" ]; then
        log_error "SHA-256 mismatch for ${pkg} (${deb_file})."
        log_error "  expected: ${expected_sha256}"
        log_error "  actual:   ${actual_sha256}"
        log_error "The downloaded package does not match the repository index; the build is aborted."
        exit 1
    fi
    log_info "Verified ${pkg}: sha256 ${actual_sha256}"
}

# Download a deb (cached across runs) and unpack its payload.
download_package() {
    local pkg="$1"
    local repo_path="$2"
    local expected_sha256="$3"
    local expected_size="$4"
    local deb_name
    deb_name="$(basename "${repo_path}")"
    local deb_file="${BUILD_DIR}/dl/${deb_name}"

    if [ ! -s "${deb_file}" ]; then
        log_info "Downloading ${pkg} (${deb_name}) ..."
        curl -fsSL --retry 3 "${TERMUX_REPO_URL}/${repo_path}" -o "${deb_file}.part"
        mv -f "${deb_file}.part" "${deb_file}"
    else
        log_info "Cached: ${deb_name}"
    fi

    verify_package_digest "${pkg}" "${deb_file}" "${expected_sha256}" "${expected_size}"
    extract_deb "${pkg}" "${deb_file}"
}

# Unpack data.tar.* out of a deb into the per package staging directory.
extract_deb() {
    local pkg="$1"
    local deb_file="$2"
    local extract_dir="${BUILD_DIR}/raw/${pkg}"
    rm -rf "${extract_dir}"
    mkdir -p "${extract_dir}"
    log_info "Unpacking ${pkg} ..."
    if ! (
        cd "${extract_dir}"
        ar -x "${deb_file}" >/dev/null 2>&1
        data_tar=""
        for candidate in data.tar.xz data.tar.gz data.tar.zst data.tar.bz2; do
            if [ -f "${candidate}" ]; then
                data_tar="${candidate}"
                break
            fi
        done
        if [ -z "${data_tar}" ]; then
            log_error "No data archive found inside ${deb_file}"
            exit 1
        fi
        extract_data_archive "${data_tar}"
    ); then
        log_error "Failed to unpack ${deb_file}"
        exit 1
    fi
}

# Extract a package payload without restoring the ownership and the
# permissions stored inside the archive: the build tree must not be influenced
# by the content of the downloaded package.
extract_data_archive() {
    local data_tar="$1"
    local -a flags=()
    if tar_supports_hardening; then
        flags=(--no-same-owner --no-same-permissions)
    else
        log_warn "The local tar does not support --no-same-owner/--no-same-permissions; the package payload may set ownership and permissions."
    fi
    case "${data_tar}" in
        *.xz) tar ${flags[@]+"${flags[@]}"} -xf "${data_tar}" ;;
        *.gz) tar ${flags[@]+"${flags[@]}"} -xzf "${data_tar}" ;;
        *.zst) tar ${flags[@]+"${flags[@]}"} --zstd -xf "${data_tar}" ;;
        *.bz2) tar ${flags[@]+"${flags[@]}"} -xjf "${data_tar}" ;;
        *)
            log_error "Unsupported package payload: ${data_tar}"
            return 1
            ;;
    esac
}

# Merge the Termux prefix of a package into the unified staging tree.
# Symlinks are kept here and dereferenced when the archives are created: the
# Android installer restores regular files only, so a stored symlink would end
# up as a plain file holding the link target.
merge_package_tree() {
    local pkg="$1"
    local src="${BUILD_DIR}/raw/${pkg}/data/data/com.termux/files/usr"
    local dst="${BUILD_DIR}/termux_usr"
    if [ ! -d "${src}" ]; then
        log_warn "Package ${pkg} does not contain the expected Termux prefix; skipping it."
        return 0
    fi
    mkdir -p "${dst}"
    if ! cp -RP "${src}/." "${dst}/"; then
        log_error "Failed to merge the Termux tree of ${pkg} into ${dst}"
        exit 1
    fi
}

# Make sure the essential packages really produced the expected binaries.
verify_staged_binaries() {
    local required
    for required in \
        "${BUILD_DIR}/termux_usr/bin/clang" \
        "${BUILD_DIR}/termux_usr/bin/clang++" \
        "${BUILD_DIR}/termux_usr/bin/lld" \
        "${BUILD_DIR}/termux_usr/bin/ld.lld"; do
        if [ ! -e "${required}" ]; then
            log_error "Expected binary missing from the staged tree: ${required}"
            exit 1
        fi
    done
}

fetch_packages() {
    log_info "Preparing build directories under ${BUILD_DIR} ..."
    mkdir -p "${BUILD_DIR}/dl" "${BUILD_DIR}/raw" "${BUILD_DIR}/state" "${OUTPUT_DIR}"
    # Rebuild the merged tree from scratch so stale files never leak in.
    rm -rf "${BUILD_DIR}/termux_usr"

    fetch_package_index

    local packages=("${CLANG_PACKAGES[@]}")
    if [ "${WITH_RUST}" -eq 1 ]; then
        packages+=("${RUST_PACKAGES[@]}")
    fi

    local pkg
    local metadata
    local repo_path
    local expected_sha256
    local expected_size
    local fetched=0
    local skipped=0
    for pkg in "${packages[@]}"; do
        metadata="$(resolve_package_metadata "${pkg}")"
        if [ -z "${metadata}" ]; then
            if is_essential_package "${pkg}"; then
                log_error "Required package '${pkg}' is missing from the Termux repository index (${TERMUX_REPO_URL})."
                exit 1
            fi
            log_warn "Package '${pkg}' is not available in the Termux repository index; skipping it."
            skipped=$((skipped + 1))
            continue
        fi
        IFS='|' read -r repo_path expected_sha256 expected_size <<< "${metadata}"
        download_package "${pkg}" "${repo_path}" "${expected_sha256}" "${expected_size}"
        merge_package_tree "${pkg}"
        fetched=$((fetched + 1))
    done

    verify_staged_binaries

    printf '%s' "${WITH_RUST}" > "${BUILD_DIR}/state/with_rust"
    log_success "Fetched ${fetched} package(s), skipped ${skipped} unavailable package(s)."
}

# ------------------------------------------------------------------------------
# 2. NORMALIZE THE STAGING TREE AND BUILD THE RELEASE ARCHIVES
# ------------------------------------------------------------------------------

# The Termux rust package ships the standard library for four architectures.
# Only the aarch64-linux-android target is relevant for the mobile app.
prune_foreign_rustlib_targets() {
    local sysroot="$1"
    local target_dir
    if [ ! -d "${sysroot}/lib/rustlib" ]; then
        return 0
    fi
    for target_dir in "${sysroot}"/lib/rustlib/*/; do
        if [ ! -d "${target_dir}" ]; then
            continue
        fi
        if [ ! -d "${target_dir}lib" ]; then
            # Not a target directory (for instance the gdb helper scripts).
            continue
        fi
        if [ "$(basename "${target_dir}")" != "${TARGET_TRIPLE}" ]; then
            log_info "Dropping the foreign rustlib target: $(basename "${target_dir}")"
            rm -rf "${target_dir}"
        fi
    done
}

# Replace the shared library symlinks of the Rust package by real files.
# The originals stay in the rustlib subtree: "rustc --print target-libdir" has
# to keep pointing at the target standard library, otherwise the dylib and
# cdylib builds cannot find libstd. The installer cannot restore symlinks
# either, so the dereferenced copy is the one the device loads.
materialize_rust_dylibs() {
    local sysroot="$1"
    RUST_DYLIBS=()
    local link
    local target
    for link in "${sysroot}"/lib/*.so; do
        if [ ! -L "${link}" ]; then
            continue
        fi
        target="$(readlink "${link}")"
        case "${target}" in
            rustlib/*) ;;
            *)
                # Development symlinks (libz.so -> libz.so.1.3.2) stay untouched.
                continue
                ;;
        esac
        if [ ! -f "${sysroot}/lib/${target}" ]; then
            log_warn "Dangling symlink in the staged tree: ${link} -> ${target}"
            continue
        fi
        cp -L "${sysroot}/lib/${target}" "${link}.materialized"
        mv -f "${link}.materialized" "${link}"
        RUST_DYLIBS+=("${link#"${sysroot}"/}")
    done
    if [ ${#RUST_DYLIBS[@]} -gt 0 ]; then
        log_info "Materialized ${#RUST_DYLIBS[@]} Rust shared library symlink(s)."
    fi
}

# Copy the merged Termux tree into a relocatable sysroot layout.
build_sysroot() {
    local merged="${BUILD_DIR}/termux_usr"
    local sysroot="${BUILD_DIR}/clang_sysroot"
    if [ ! -d "${merged}" ]; then
        log_error "No staged Termux tree found at ${merged}. Run 'fetch' first."
        exit 1
    fi

    log_info "Normalizing the staging tree into ${sysroot} ..."
    rm -rf "${sysroot}"
    # The cached soname map describes the previous sysroot: it is stale now.
    rm -f "${BUILD_DIR}/soname_map.json"
    mkdir -p "${sysroot}/bin" "${sysroot}/lib" "${sysroot}/include" "${sysroot}/share" "${sysroot}/etc/tls"

    local dir
    for dir in bin lib include share; do
        if [ -d "${merged}/${dir}" ]; then
            cp -RP "${merged}/${dir}/." "${sysroot}/${dir}/"
        fi
    done
    if [ -f "${merged}/etc/tls/cert.pem" ]; then
        cp -RP "${merged}/etc/tls/cert.pem" "${sysroot}/etc/tls/cert.pem"
    fi

    prune_foreign_rustlib_targets "${sysroot}"
    materialize_rust_dylibs "${sysroot}"

    # Everything in bin/ and every shared library has to stay executable.
    chmod 755 "${sysroot}/bin/"* 2>/dev/null || true
    chmod 755 "${sysroot}/lib/"*.so* 2>/dev/null || true
}

# Point every ELF binary and shared library at the relocatable library folder.
patch_elf_rpath() {
    local sysroot="$1"
    if ! command -v patchelf >/dev/null 2>&1; then
        log_warn "patchelf is not installed; the ELF RUNPATH keeps the Termux prefix and LD_LIBRARY_PATH is required on device."
        return 0
    fi

    log_info "Patching ELF RUNPATH to '\$ORIGIN/../lib' for relocatability ..."
    local file_path
    local patched=0
    while IFS= read -r -d '' file_path; do
        if is_elf_file "${file_path}"; then
            if patchelf --set-rpath '$ORIGIN/../lib' "${file_path}" 2>/dev/null; then
                patched=$((patched + 1))
            else
                log_warn "Could not patch the RUNPATH of ${file_path}"
            fi
        fi
    done < <(find "${sysroot}/bin" -maxdepth 1 -type f -print0 2>/dev/null)
    while IFS= read -r -d '' file_path; do
        if is_elf_file "${file_path}"; then
            if patchelf --set-rpath '$ORIGIN/../lib' "${file_path}" 2>/dev/null; then
                patched=$((patched + 1))
            else
                log_warn "Could not patch the RUNPATH of ${file_path}"
            fi
        fi
    done < <(find "${sysroot}/lib" -maxdepth 1 -type f -name '*.so*' -print0 2>/dev/null)
    log_info "Patched ${patched} ELF object(s)."
}

# List the entries of an archive (one path per line, no trailing slash).
zip_listing() {
    local zip_file="$1"
    if command -v unzip >/dev/null 2>&1; then
        unzip -Z1 "${zip_file}" 2>/dev/null | sed -e 's:/$::' -e '/^$/d'
    else
        python3 - "${zip_file}" <<'PYTHON'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as archive:
    for name in archive.namelist():
        print(name.rstrip("/"))
PYTHON
    fi
}

# Fail loudly when an archive does not contain an expected entry.
# The listing is fed through a here string on purpose: a "grep -q" pipeline
# would terminate the producer with SIGPIPE and trip over "pipefail".
verify_zip_contains() {
    local zip_file="$1"
    shift
    local listing
    local entry
    listing="$(zip_listing "${zip_file}")"
    for entry in "$@"; do
        if grep -qxF "${entry}" <<< "${listing}"; then
            continue
        fi
        if awk -v prefix="${entry}/" 'index($0, prefix) == 1 { found = 1; exit } END { exit !found }' <<< "${listing}"; then
            continue
        fi
        log_error "Archive ${zip_file} is missing the expected entry '${entry}'."
        exit 1
    done
}

# Create an archive with paths relative to the sysroot root.
create_zip() {
    local zip_file="$1"
    shift
    local entries=("$@")
    if [ ${#entries[@]} -eq 0 ]; then
        log_error "Refusing to create an empty archive: ${zip_file}"
        exit 1
    fi

    rm -f "${zip_file}"
    log_info "Creating $(basename "${zip_file}") ..."
    if command -v zip >/dev/null 2>&1; then
        (
            cd "${BUILD_DIR}/clang_sysroot"
            zip -q -r "${ZIP_COMPRESSION}" "${zip_file}" "${entries[@]}"
        )
    else
        (
            cd "${BUILD_DIR}/clang_sysroot"
            python3 - "${zip_file}" "${entries[@]}" <<'PYTHON'
import os, sys, zipfile

archive_path = sys.argv[1]
with zipfile.ZipFile(archive_path, "w", zipfile.ZIP_DEFLATED) as archive:
    for entry in sys.argv[2:]:
        if os.path.isdir(entry):
            for root, _dirs, files in os.walk(entry):
                for name in sorted(files):
                    full = os.path.join(root, name)
                    archive.write(full, os.path.relpath(full, "."))
        else:
            archive.write(entry, entry)
PYTHON
        )
    fi
    if [ ! -s "${zip_file}" ]; then
        log_error "Failed to create ${zip_file}"
        exit 1
    fi
}

# Log the shared libraries that could not be resolved inside the sysroot.
report_unresolved_dependencies() {
    local report_file="$1"
    local line
    if [ ! -s "${report_file}" ]; then
        return 0
    fi
    while IFS= read -r line; do
        log_warn "Unresolved shared library dependency: ${line}"
    done < "${report_file}"
}

# Resolve the shared libraries required by the given ELF binaries.
# The transitive closure is computed from the ELF dynamic sections so that the
# release archives always contain the libraries needed on the device.
# The resolved paths are printed relative to the sysroot, one per line.
resolve_runtime_libraries() {
    local sysroot="$1"
    shift
    SONAME_CACHE_FILE="${BUILD_DIR}/soname_map.json" \
        python3 - "${sysroot}" "$@" <<'PYTHON'
import json
import os
import struct
import sys

# Libraries provided by the Android platform itself.
SYSTEM_LIBRARIES = {
    "libc.so",
    "libm.so",
    "libdl.so",
    "liblog.so",
    "libandroid.so",
    "libz.so",
    "libstdc++.so",
    "libjnigraphics.so",
    "libgcc_s.so.1",
}

ELF_HEADER_SIZE = 64
PROGRAM_HEADER_SIZE = 56
DYNAMIC_ENTRY_SIZE = 16
# Upper bound of the dynamic string table that is read for one object.
MAX_STRTAB_WINDOW = 4096


def read_dynamic(path):
    """Return the (needed, soname) entries of an ELF64 object.

    Only the ELF header, the program headers, the dynamic section and the
    needed part of the dynamic string table are read: a shared library of the
    toolchain is bigger than 100 MB and must never be loaded as a whole.
    """
    try:
        with open(path, "rb") as handle:
            header = handle.read(ELF_HEADER_SIZE)
            if len(header) < ELF_HEADER_SIZE or header[:4] != b"\x7fELF" or header[4] != 2:
                return [], None
            endian = "<" if header[5] == 1 else ">"
            phoff = struct.unpack_from(endian + "Q", header, 32)[0]
            phentsize = struct.unpack_from(endian + "H", header, 54)[0]
            phnum = struct.unpack_from(endian + "H", header, 56)[0]

            handle.seek(phoff)
            phdrs = handle.read(phentsize * phnum)
            if len(phdrs) < phentsize * phnum:
                return [], None

            loads = []
            dynamic = None
            for index in range(phnum):
                offset = index * phentsize
                p_type = struct.unpack_from(endian + "I", phdrs, offset)[0]
                p_offset, p_vaddr, _p_paddr, p_filesz = struct.unpack_from(
                    endian + "QQQQ", phdrs, offset + 8)
                if p_type == 1:
                    loads.append((p_vaddr, p_offset, p_filesz))
                elif p_type == 2:
                    dynamic = (p_offset, p_filesz)
            if dynamic is None:
                return [], None

            def to_offset(vaddr):
                for base, offset, size in loads:
                    if base <= vaddr < base + size:
                        return offset + (vaddr - base)
                return None

            handle.seek(dynamic[0])
            raw = handle.read(dynamic[1])

            tags = []
            strtab = None
            offset = 0
            while offset + DYNAMIC_ENTRY_SIZE <= len(raw):
                tag, value = struct.unpack_from(endian + "qQ", raw, offset)
                if tag == 0:
                    break
                tags.append((tag, value))
                if tag == 5:
                    strtab = value
                offset += DYNAMIC_ENTRY_SIZE
            if strtab is None:
                return [], None
            str_offset = to_offset(strtab)
            if str_offset is None:
                return [], None

            needed_indices = [value for tag, value in tags if tag == 1]
            soname_index = None
            for tag, value in tags:
                if tag == 14:
                    soname_index = value
                    break

            # The string table ends with the segment holding it.
            str_size = MAX_STRTAB_WINDOW
            for _base, file_offset, size in loads:
                if file_offset <= str_offset < file_offset + size:
                    str_size = file_offset + size - str_offset
                    break
            indices = list(needed_indices)
            if soname_index is not None:
                indices.append(soname_index)
            window = str_size
            if indices:
                window = min(window, max(indices) + MAX_STRTAB_WINDOW)
            handle.seek(str_offset)
            strtab_data = handle.read(window)

            def string_at(index):
                if index >= len(strtab_data):
                    return ""
                stop = strtab_data.find(b"\x00", index)
                if stop < 0:
                    return ""
                return strtab_data[index:stop].decode("utf-8", "replace")

            needed = [string_at(value) for value in needed_indices]
            soname = string_at(soname_index) if soname_index is not None else None
            return needed, soname
    except OSError:
        return [], None


sysroot = sys.argv[1]
roots = sys.argv[2:]
libdir = os.path.join(sysroot, "lib")

entries = {}
if os.path.isdir(libdir):
    for name in sorted(os.listdir(libdir)):
        path = os.path.join(libdir, name)
        if os.path.isfile(path):
            entries[name] = path


def load_soname_cache(cache_path):
    """Return the cached soname map, or an empty map when there is none."""
    if not cache_path or not os.path.isfile(cache_path):
        return {}
    try:
        with open(cache_path, encoding="utf-8") as handle:
            cached = json.load(handle)
    except (OSError, ValueError):
        return {}
    if not isinstance(cached, dict):
        return {}
    return {str(soname): str(path) for soname, path in cached.items()}


def store_soname_cache(cache_path, sonames):
    if not cache_path:
        return
    try:
        with open(cache_path, "w", encoding="utf-8") as handle:
            json.dump(sonames, handle)
    except OSError:
        pass


# The soname map requires every shared library of the sysroot to be parsed and
# does not change while the archives are created: it is computed once and then
# reused by the following resolutions.
cache_path = os.environ.get("SONAME_CACHE_FILE", "")
sonames = load_soname_cache(cache_path)
if not sonames:
    sonames = {}
    for name, path in entries.items():
        if ".so" not in name:
            continue
        _needed, soname = read_dynamic(os.path.realpath(path))
        if soname:
            sonames.setdefault(soname, path)
    store_soname_cache(cache_path, sonames)


def lookup(name):
    if name in entries:
        return entries[name]
    if name in sonames:
        return sonames[name]
    for candidate, path in entries.items():
        if candidate.startswith(name + "."):
            return path
    return None


resolved = []
seen = set()
unresolved = []
queue = list(roots)
while queue:
    item = queue.pop(0)
    real = os.path.realpath(item)
    if real in seen:
        continue
    seen.add(real)
    needed, _soname = read_dynamic(real)
    for dependency in needed:
        if dependency in SYSTEM_LIBRARIES:
            continue
        target = lookup(dependency)
        if target is None:
            unresolved.append((os.path.basename(item), dependency))
            continue
        relative = os.path.relpath(target, sysroot)
        if relative not in resolved:
            resolved.append(relative)
        queue.append(target)

for relative in sorted(resolved):
    print(relative)
for owner, dependency in unresolved:
    sys.stderr.write("%s needs %s\n" % (owner, dependency))
PYTHON
}

# Collect the clang/LLVM payload of the main toolchain archive.
# The resulting paths are stored in the global ZIP_ENTRIES array.
clang_zip_entries() {
    local sysroot="$1"
    ZIP_ENTRIES=()
    local name
    local path
    local binary

    for name in clang clang++ cc c++ clang-21 clang++-21 clang-cpp clang-cl; do
        if [ -f "${sysroot}/bin/${name}" ] || [ -L "${sysroot}/bin/${name}" ]; then
            ZIP_ENTRIES+=("bin/${name}")
        fi
    done
    for name in lld ld.lld ld.lld.lld ld64.lld wasm-ld ld; do
        if [ -f "${sysroot}/bin/${name}" ] || [ -L "${sysroot}/bin/${name}" ]; then
            ZIP_ENTRIES+=("bin/${name}")
        fi
    done
    while IFS= read -r path; do
        ZIP_ENTRIES+=("${path#"${sysroot}"/}")
    done < <(find "${sysroot}/bin" -maxdepth 1 \( -type f -o -type l \) -name 'llvm-*' | sort)

    # The runtime libraries required by the clang driver and the LLVM tools.
    local -a roots=()
    for binary in "${ZIP_ENTRIES[@]}"; do
        case "${binary}" in
            bin/*) roots+=("${sysroot}/${binary}") ;;
        esac
    done
    if [ ${#roots[@]} -gt 0 ]; then
        while IFS= read -r path; do
            if [ -n "${path}" ]; then
                ZIP_ENTRIES+=("${path}")
            fi
        done < <(resolve_runtime_libraries "${sysroot}" "${roots[@]}" 2>"${BUILD_DIR}/unresolved-clang.txt")
        report_unresolved_dependencies "${BUILD_DIR}/unresolved-clang.txt"
    fi

    # The clang resource headers must keep their lib/clang/<version>/include path.
    while IFS= read -r path; do
        ZIP_ENTRIES+=("${path#"${sysroot}"/}")
    done < <(find "${sysroot}/lib/clang" -mindepth 2 -maxdepth 2 -type d -name include 2>/dev/null | sort)
    if [ -d "${sysroot}/include" ]; then
        ZIP_ENTRIES+=("include")
    fi
    if [ -d "${sysroot}/share" ]; then
        ZIP_ENTRIES+=("share")
    fi
    if [ -f "${sysroot}/etc/tls/cert.pem" ]; then
        ZIP_ENTRIES+=("etc/tls/cert.pem")
    fi
}

# Remove the archives left over by a previous build: only the archives
# produced by the current run may end up in the release.
remove_stale_archives() {
    local archive
    local removed=0
    while IFS= read -r -d '' archive; do
        log_info "Removing the stale archive: $(basename "${archive}")"
        rm -f "${archive}"
        removed=$((removed + 1))
    done < <(find "${OUTPUT_DIR}" -maxdepth 1 -type f -name '*.zip' -print0 2>/dev/null)
    if [ "${removed}" -gt 0 ]; then
        log_warn "Removed ${removed} stale archive(s) from ${OUTPUT_DIR}."
    fi
}

# Remember an archive produced by the current run: the release manifest only
# describes the archives of this run.
record_packaged_archive() {
    local archive
    archive="$(basename "$1")"
    PACKAGED_ARCHIVES+=("${archive}")
    mkdir -p "${BUILD_DIR}/state"
    printf '%s\n' "${PACKAGED_ARCHIVES[@]}" > "${BUILD_DIR}/state/archives"
}

package_release() {
    local sysroot="${BUILD_DIR}/clang_sysroot"
    local with_rust="${WITH_RUST}"
    if [ -f "${BUILD_DIR}/state/with_rust" ]; then
        with_rust="$(cat "${BUILD_DIR}/state/with_rust")"
    fi
    require_command python3

    build_sysroot
    patch_elf_rpath "${sysroot}"

    mkdir -p "${OUTPUT_DIR}"
    # Only the archives of this run may be published.
    remove_stale_archives
    PACKAGED_ARCHIVES=()
    mkdir -p "${BUILD_DIR}/state"
    : > "${BUILD_DIR}/state/archives"

    # Package 1: the Clang/LLVM toolchain.
    clang_zip_entries "${sysroot}"
    if [ ${#ZIP_ENTRIES[@]} -eq 0 ]; then
        log_error "The staged tree does not contain any clang payload."
        exit 1
    fi
    create_zip "${OUTPUT_DIR}/clang_toolchain_aarch64.zip" "${ZIP_ENTRIES[@]}"
    record_packaged_archive "${OUTPUT_DIR}/clang_toolchain_aarch64.zip"
    verify_zip_contains "${OUTPUT_DIR}/clang_toolchain_aarch64.zip" \
        "bin/clang" "bin/clang++" "bin/lld" "bin/ld.lld"

    if [ "${with_rust}" != "1" ]; then
        log_success "Clang toolchain archive created in: ${OUTPUT_DIR}"
        return 0
    fi

    # Package 2: rustc, cargo and the aarch64-linux-android sysroot.
    local rust_entries=()
    local entry
    local path
    local -a rust_roots=()
    for entry in bin/rustc bin/cargo; do
        if [ -f "${sysroot}/${entry}" ] || [ -L "${sysroot}/${entry}" ]; then
            rust_entries+=("${entry}")
            rust_roots+=("${sysroot}/${entry}")
        fi
    done
    if [ -d "${sysroot}/lib/rustlib" ]; then
        rust_entries+=("lib/rustlib")
    fi
    # The runtime libraries required by rustc and cargo.
    if [ ${#rust_roots[@]} -gt 0 ]; then
        while IFS= read -r path; do
            if [ -n "${path}" ]; then
                rust_entries+=("${path}")
            fi
        done < <(resolve_runtime_libraries "${sysroot}" "${rust_roots[@]}" 2>"${BUILD_DIR}/unresolved-rust.txt")
        report_unresolved_dependencies "${BUILD_DIR}/unresolved-rust.txt"
    fi
    # The standard library dylib is needed to link dynamically linked crates.
    for entry in "${RUST_DYLIBS[@]}"; do
        case "$(basename "${entry}")" in
            libstd-*.so) rust_entries+=("${entry}") ;;
        esac
    done
    if [ -f "${sysroot}/etc/tls/cert.pem" ]; then
        rust_entries+=("etc/tls/cert.pem")
    fi
    create_zip "${OUTPUT_DIR}/rust_aarch64.zip" "${rust_entries[@]}"
    record_packaged_archive "${OUTPUT_DIR}/rust_aarch64.zip"
    verify_zip_contains "${OUTPUT_DIR}/rust_aarch64.zip" "bin/rustc" "bin/cargo"

    # Package 3: the rust-analyzer language server.
    local analyzer_entries=()
    if [ -f "${sysroot}/bin/rust-analyzer" ]; then
        analyzer_entries+=("bin/rust-analyzer")
    fi
    if [ ${#analyzer_entries[@]} -eq 0 ]; then
        log_error "rust-analyzer is missing from the staged tree; cannot build rust_analyzer.zip"
        exit 1
    fi
    create_zip "${OUTPUT_DIR}/rust_analyzer.zip" "${analyzer_entries[@]}"
    record_packaged_archive "${OUTPUT_DIR}/rust_analyzer.zip"
    verify_zip_contains "${OUTPUT_DIR}/rust_analyzer.zip" "bin/rust-analyzer"

    # Package 4: clippy and rustfmt.
    local clippy_entries=()
    for entry in bin/rustfmt bin/cargo-fmt bin/clippy-driver bin/cargo-clippy; do
        if [ -f "${sysroot}/${entry}" ] || [ -L "${sysroot}/${entry}" ]; then
            clippy_entries+=("${entry}")
        fi
    done
    if [ ${#clippy_entries[@]} -eq 0 ]; then
        log_error "Neither rustfmt nor clippy is present in the staged tree; cannot build clippy_fmt.zip"
        exit 1
    fi
    create_zip "${OUTPUT_DIR}/clippy_fmt.zip" "${clippy_entries[@]}"
    record_packaged_archive "${OUTPUT_DIR}/clippy_fmt.zip"

    # Package 5: the linker drivers.
    local linker_entries=()
    for entry in bin/lld bin/ld.lld bin/clang bin/clang++; do
        if [ -f "${sysroot}/${entry}" ] || [ -L "${sysroot}/${entry}" ]; then
            linker_entries+=("${entry}")
        fi
    done
    if [ ${#linker_entries[@]} -eq 0 ]; then
        log_error "No linker driver found in the staged tree; cannot build linker_tools.zip"
        exit 1
    fi
    create_zip "${OUTPUT_DIR}/linker_tools.zip" "${linker_entries[@]}"
    record_packaged_archive "${OUTPUT_DIR}/linker_tools.zip"
    verify_zip_contains "${OUTPUT_DIR}/linker_tools.zip" "bin/lld" "bin/ld.lld"

    log_success "All packages built successfully in: ${OUTPUT_DIR}"
}

# ------------------------------------------------------------------------------
# 3. RELEASE MANIFEST AND CHECKSUMS
# ------------------------------------------------------------------------------

write_release_manifest() {
    require_command python3
    local state_file="${BUILD_DIR}/state/archives"
    local -a archives=()
    local archive
    if [ ! -s "${state_file}" ]; then
        log_error "No packaged archive is recorded in ${state_file}; run the 'package' command first."
        exit 1
    fi
    while IFS= read -r archive; do
        [ -n "${archive}" ] || continue
        archives+=("${archive}")
    done < "${state_file}"
    if [ ${#archives[@]} -eq 0 ]; then
        log_error "The archive list of ${state_file} is empty; run the 'package' command first."
        exit 1
    fi
    log_info "Writing ${MANIFEST_NAME} and ${CHECKSUM_NAME} ..."
    python3 - \
        "${OUTPUT_DIR}" "${MANIFEST_NAME}" "${CHECKSUM_NAME}" "${RELEASE_NAME}" \
        "${VERSION}" "${TAG}" "${PUBLISHED_AT}" "${TARGET_TRIPLE}" "${ANDROID_API}" \
        "${archives[@]}" <<'PYTHON'
import hashlib
import json
import os
import sys

out_dir, manifest_name, checksum_name, release_name, version, tag, published_at, target, api_level = sys.argv[1:10]
# The archives of the current build follow the fixed arguments.
archives = [name for name in sys.argv[10:] if name]

# Every archive is rooted at the toolchain directory ("bin/...", "lib/..."), so
# "installPath" is empty: the app extracts the archive straight into the
# toolchain directory. A non empty value would be the relative sub directory
# the archive is unpacked into.
ASSET_META = {
    "clang_toolchain_aarch64.zip": {
        "id": "clang_toolchain",
        "name": "Clang & LLVM Toolchain (aarch64-android)",
        "installPath": "",
        "description": "clang, clang++, lld, LLVM runtime libraries and headers.",
        # The archives are installed into the same directory: an archive that
        # needs the libraries of another one has to be installed after it.
        "requires": [],
    },
    "rust_aarch64.zip": {
        "id": "rust_aarch64",
        "name": "Rust Compiler & Cargo (aarch64-android)",
        "installPath": "",
        "description": "rustc, cargo and the aarch64-linux-android standard library.",
        "requires": [],
    },
    "rust_analyzer.zip": {
        "id": "rust_analyzer",
        "name": "rust-analyzer Language Server",
        "installPath": "",
        "description": "rust-analyzer LSP daemon for diagnostics and completion.",
        "requires": [],
    },
    "clippy_fmt.zip": {
        "id": "clippy_fmt",
        "name": "Clippy & rustfmt Tools",
        "installPath": "",
        "description": "clippy-driver, cargo-clippy, rustfmt and cargo-fmt.",
        # rustfmt and clippy-driver load librustc_driver-*.so, which is
        # shipped by the Rust compiler archive.
        "requires": ["rust_aarch64"],
    },
    "linker_tools.zip": {
        "id": "linker_tools",
        "name": "Linker Tools (aarch64-android)",
        "installPath": "",
        "description": "lld and ld.lld linker drivers used to link Rust binaries.",
        # lld loads libLLVM.so, libz and libc++_shared.so, which are shipped
        # by the Clang toolchain archive.
        "requires": ["clang_toolchain"],
    },
}


def sha256_of(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


# Only the archives produced by the current build are described: a leftover
# archive of an earlier build must never be published.
if not archives:
    sys.stderr.write("No release archives were recorded for this build.\n")
    sys.exit(1)

assets = []
for archive in archives:
    meta = ASSET_META.get(archive)
    if meta is None:
        slug = archive[:-4]
        if slug.endswith("_aarch64"):
            slug = slug[: -len("_aarch64")]
        slug = slug.replace("-", "_")
        meta = {
            "id": slug,
            "name": archive,
            "installPath": "",
            "description": "RustDroid toolchain package.",
            "requires": [],
        }
    path = os.path.join(out_dir, archive)
    if not os.path.isfile(path):
        sys.stderr.write("The release archive %s is missing from %s\n" % (archive, out_dir))
        sys.exit(1)
    assets.append(
        {
            "id": meta["id"],
            "name": meta["name"],
            "file": archive,
            "sizeBytes": os.path.getsize(path),
            "sha256": sha256_of(path),
            "installPath": meta["installPath"],
            "requires": list(meta["requires"]),
            "description": meta["description"],
        }
    )

manifest = {
    "schemaVersion": 1,
    "name": release_name,
    "version": version,
    "tag": tag,
    "publishedAt": published_at,
    "target": target,
    "androidApiLevel": int(api_level),
    "assets": assets,
}

with open(os.path.join(out_dir, manifest_name), "w", encoding="utf-8") as handle:
    json.dump(manifest, handle, indent=2)
    handle.write("\n")

with open(os.path.join(out_dir, checksum_name), "w", encoding="utf-8") as handle:
    for asset in assets:
        handle.write("%s  %s\n" % (asset["sha256"], asset["file"]))
PYTHON
    log_success "Manifest written: ${OUTPUT_DIR}/${MANIFEST_NAME}"
    log_success "Checksums written: ${OUTPUT_DIR}/${CHECKSUM_NAME}"
}

# ------------------------------------------------------------------------------
# MAIN DISPATCH
# ------------------------------------------------------------------------------

parse_options() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --with-rust)
                WITH_RUST=1
                ;;
            --output-dir)
                if [ $# -lt 2 ]; then
                    log_error "Missing value for --output-dir"
                    exit 1
                fi
                OUTPUT_DIR="$2"
                shift
                ;;
            --work-dir)
                if [ $# -lt 2 ]; then
                    log_error "Missing value for --work-dir"
                    exit 1
                fi
                BUILD_DIR="$2"
                shift
                ;;
            --version)
                if [ $# -lt 2 ]; then
                    log_error "Missing value for --version"
                    exit 1
                fi
                VERSION="$2"
                shift
                ;;
            --tag)
                if [ $# -lt 2 ]; then
                    log_error "Missing value for --tag"
                    exit 1
                fi
                TAG="$2"
                shift
                ;;
            --published-at)
                if [ $# -lt 2 ]; then
                    log_error "Missing value for --published-at"
                    exit 1
                fi
                PUBLISHED_AT="$2"
                shift
                ;;
            --repo-url)
                if [ $# -lt 2 ]; then
                    log_error "Missing value for --repo-url"
                    exit 1
                fi
                TERMUX_REPO_URL="$2"
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
        shift
    done

    if [ -z "${TAG}" ]; then
        TAG="clang-toolchain-v${VERSION}"
    fi
    if [ -z "${PUBLISHED_AT}" ]; then
        PUBLISHED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    fi
    # The packages are downloaded over https: an unencrypted repository would
    # let a man in the middle replace the toolchain.
    case "${TERMUX_REPO_URL}" in
        https://*|HTTPS://*) ;;
        *)
            log_error "The Termux repository URL must use https:// (got: ${TERMUX_REPO_URL})"
            exit 1
            ;;
    esac
    BUILD_DIR="$(absolute_path "${BUILD_DIR}")"
    OUTPUT_DIR="$(absolute_path "${OUTPUT_DIR}")"
}

main() {
    local cmd="all"
    if [ $# -gt 0 ]; then
        cmd="$1"
        shift
    fi
    parse_options "$@"

    check_prerequisites

    case "${cmd}" in
        fetch)
            fetch_packages
            ;;
        package)
            package_release
            ;;
        manifest)
            write_release_manifest
            ;;
        all)
            fetch_packages
            package_release
            write_release_manifest
            ;;
        help|--help|-h)
            usage
            ;;
        *)
            log_error "Unknown command: ${cmd}"
            usage
            exit 1
            ;;
    esac

    log_success "Command '${cmd}' finished successfully."
}

main "$@"
