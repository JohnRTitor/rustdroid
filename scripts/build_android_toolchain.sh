#!/usr/bin/env bash
# ==============================================================================
# RustDroid Android Toolchain Build & Packaging Automation Script
#
# Generates, cross-compiles, patches, and packages aarch64-linux-android
# toolchain artifacts for the on-device RustDroid IDE on Android:
#   - rustc & cargo (Rust Compiler & Package Manager)
#   - rust-analyzer (Language Server Protocol LSP daemon)
#   - clippy & rustfmt (Linting & Code Formatting tools)
#   - lld & clang tools (Android dynamic linker & Bionic runtime support)
#   - rust-std sysroot (libstd for aarch64-linux-android)
#   - CA certificates bundle (for Cargo crates.io HTTPS fetching)
#
# Usage:
#   ./scripts/build_android_toolchain.sh [COMMAND] [OPTIONS]
#
# Commands:
#   fetch-all     (Default) Download & repackage verified Termux aarch64 binaries
#   build-ra      Cross-compile rust-analyzer from source via cargo-ndk
#   build-cargo   Cross-compile cargo from source with vendored OpenSSL
#   package-zips  Assemble final .zip packages for RustDroid Toolchain Manager
#   push-device   Push toolchain directory directly to connected Android device
#   serve [port]  Host toolchain packages locally with adb reverse for device
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${WORKSPACE_ROOT}/build/toolchain_build"
OUTPUT_DIR="${WORKSPACE_ROOT}/build/toolchain_output"
TARGET_TRIPLE="aarch64-linux-android"
ANDROID_API=24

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

# Cached result of the "tar" capability probe.
TAR_HARDENING_STATE="unknown"

# "read -N" is only available from bash 4.1 on: the ELF detection uses it to
# read the magic bytes without forking a helper process.
BASH_READ_N_SUPPORTED=0
if [ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 1 ]; }; then
    BASH_READ_N_SUPPORTED=1
fi

# Add nix tools to PATH if present
export PATH="/nix/store/qs7s4x8zfx363gvfwfvpbasanx7qfzp0-zip-3.0/bin:/nix/store/7af934aj137dhmnjpjdxsmvi5x9jmlvw-unzip-6.0/bin:${PATH}"

# Ensure required host utilities
check_prerequisites() {
    local missing=()
    for cmd in curl ar xz; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done
    if [ ${#missing[@]} -gt 0 ]; then
        log_error "Missing required build tools: ${missing[*]}"
        exit 1
    fi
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

# Print the pool path, the SHA-256 digest and the size of a package.
# The three values are separated by "|" so that a missing digest never shifts
# the other fields. Nothing is printed when the package is absent.
# Uses only POSIX awk features so it also works with mawk on the CI runners.
# The parser is shared with scripts/build_clang_toolchain.sh: both scripts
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

# Verify a downloaded package against the digests published in the repository
# index: a corrupted or tampered package must never reach the build tree.
verify_package_digest() {
    local pkg="$1"
    local deb_file="$2"
    local expected_sha256="$3"
    local expected_size="$4"

    # A package without a published digest cannot be verified at all: the
    # build is aborted instead of shipping an unverified package.
    if [ -z "$expected_sha256" ]; then
        log_error "The repository index does not publish a SHA-256 digest for $pkg: the package cannot be verified and the build is aborted."
        exit 1
    fi

    if [ -n "$expected_size" ]; then
        local actual_size
        actual_size="$(file_size "${deb_file}")"
        if [ "$actual_size" != "$expected_size" ]; then
            log_error "Size mismatch for $pkg ($deb_file): the index announces $expected_size bytes, the file has $actual_size bytes."
            exit 1
        fi
    fi

    local actual_sha256
    actual_sha256="$(sha256_of_file "${deb_file}")"
    if [ "$actual_sha256" != "$expected_sha256" ]; then
        log_error "SHA-256 mismatch for $pkg ($deb_file)."
        log_error "  expected: $expected_sha256"
        log_error "  actual:   $actual_sha256"
        log_error "The downloaded package does not match the repository index; the build is aborted."
        exit 1
    fi
    log_info "Verified $pkg: sha256 $actual_sha256"
}

# Zip helper that falls back gracefully
create_zip() {
    local zip_file="$1"
    shift
    local files=("$@")
    if command -v zip &>/dev/null; then
        zip -q -r9 "$zip_file" "${files[@]}"
    elif command -v python3 &>/dev/null; then
        python3 -c "
import zipfile, os, sys
zf = zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED)
for arg in sys.argv[2:]:
    if os.path.isdir(arg):
        for root, _, fnames in os.walk(arg):
            for f in fnames:
                full = os.path.join(root, f)
                zf.write(full, os.path.relpath(full, '.'))
    else:
        zf.write(arg, os.path.basename(arg))
zf.close()
" "$zip_file" "${files[@]}"
    else
        log_error "Neither 'zip' nor 'python3' available to create $zip_file"
        exit 1
    fi
}

# ------------------------------------------------------------------------------
# 1. FETCH & REPACKAGE VERIFIED TERMUX AARCH64 PACKAGES
# ------------------------------------------------------------------------------
fetch_and_repackage() {
    log_info "Preparing build directories at: ${BUILD_DIR}"
    mkdir -p "${BUILD_DIR}/dl"
    mkdir -p "${BUILD_DIR}/raw_extract"
    mkdir -p "${BUILD_DIR}/sysroot"
    mkdir -p "${OUTPUT_DIR}"

    local REPO_URL="https://packages.termux.dev/apt/termux-main"

    log_info "Fetching package index from Termux aarch64 repository..."
    local PKG_INDEX_GZ="${BUILD_DIR}/Packages.gz"
    # The index is the file the shared package parser reads.
    local PKG_INDEX="${BUILD_DIR}/Packages"
    curl -fsSL --retry 3 "${REPO_URL}/dists/stable/main/binary-aarch64/Packages.gz" -o "${PKG_INDEX_GZ}"
    gzip -dc "${PKG_INDEX_GZ}" > "${PKG_INDEX}"

    # Extract target deb filenames from index
    local PKGS_NEEDED=(
        "rust"
        "rust-std-aarch64-linux-android"
        "rust-analyzer"
        "lld"
        "libllvm"
        "libc++"
        "libandroid-execinfo"
        "openssl"
        "zlib"
        "ca-certificates"
    )

    log_info "Resolving exact deb package paths..."
    # The package payload must not be able to set the ownership and the
    # permissions of the build tree.
    local -a TAR_SAFE_FLAGS=()
    if tar_supports_hardening; then
        TAR_SAFE_FLAGS=(--no-same-owner --no-same-permissions)
    else
        log_warn "The local tar does not support --no-same-owner/--no-same-permissions; the package payload may set ownership and permissions."
    fi
    for pkg in "${PKGS_NEEDED[@]}"; do
        local metadata
        # The package index is parsed with POSIX awk only: the GitHub runners
        # ship mawk, which rejects the gawk "match(s, re, array)" extension.
        # The parser is the one of scripts/build_clang_toolchain.sh: the pool
        # path, the SHA-256 digest and the size of the package are separated
        # by "|" so that a missing digest never shifts the fields.
        metadata="$(resolve_package_metadata "$pkg")"
        if [ -z "$metadata" ]; then
            log_error "Required package '${pkg}' is missing from the Termux package index (${PKG_INDEX})."
            exit 1
        fi
        local deb_path
        local expected_sha256
        local expected_size
        IFS='|' read -r deb_path expected_sha256 expected_size <<< "$metadata"
        local deb_filename
        deb_filename="$(basename "$deb_path")"
        local target_deb="${BUILD_DIR}/dl/${deb_filename}"

        if [ ! -f "$target_deb" ]; then
            log_info "Downloading $pkg ($deb_filename)..."
            curl -fsSL --retry 3 "${REPO_URL}/${deb_path}" -o "$target_deb"
        else
            log_info "Cached: $deb_filename"
        fi

        verify_package_digest "$pkg" "$target_deb" "$expected_sha256" "$expected_size"

        # Extract deb into raw_extract
        log_info "Unpacking $deb_filename..."
        (
            cd "${BUILD_DIR}/raw_extract"
            ar -x "$target_deb" data.tar.xz 2>/dev/null || ar -x "$target_deb" data.tar.gz 2>/dev/null
            if [ -f data.tar.xz ]; then
                tar ${TAR_SAFE_FLAGS[@]+"${TAR_SAFE_FLAGS[@]}"} -xf data.tar.xz
                rm -f data.tar.xz
            elif [ -f data.tar.gz ]; then
                tar ${TAR_SAFE_FLAGS[@]+"${TAR_SAFE_FLAGS[@]}"} -xzf data.tar.gz
                rm -f data.tar.gz
            fi
        )
    done

    log_info "Normalizing directory structure into unified sysroot..."
    local TERMUX_USR="${BUILD_DIR}/raw_extract/data/data/com.termux/files/usr"
    local SYSROOT="${BUILD_DIR}/sysroot"
    rm -rf "${SYSROOT}"
    mkdir -p "${SYSROOT}/bin"
    mkdir -p "${SYSROOT}/lib"
    mkdir -p "${SYSROOT}/etc/tls"

    # Copy binaries
    cp -P "${TERMUX_USR}"/bin/rustc "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/cargo "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/rust-analyzer "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/rustfmt "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/cargo-fmt "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/clippy-driver "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/cargo-clippy "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/lld "${SYSROOT}/bin/" || true
    cp -P "${TERMUX_USR}"/bin/ld.lld "${SYSROOT}/bin/" || true

    # Copy shared libraries and rustlib
    cp -P "${TERMUX_USR}"/lib/*.so* "${SYSROOT}/lib/" 2>/dev/null || true
    if [ -d "${TERMUX_USR}/lib/rustlib" ]; then
        cp -rP "${TERMUX_USR}/lib/rustlib" "${SYSROOT}/lib/"
    fi

    # Copy CA certificates
    if [ -f "${TERMUX_USR}/etc/tls/cert.pem" ]; then
        cp -P "${TERMUX_USR}/etc/tls/cert.pem" "${SYSROOT}/etc/tls/cert.pem"
    fi

    # Create clang/linker compatibility symlink if needed
    (
        cd "${SYSROOT}/bin"
        if [ ! -f "clang" ] && [ -f "ld.lld" ]; then
            # Provide a dummy clang wrapper invoking ld.lld when cargo asks for clang
            cat << 'WRAPPER' > clang
#!/system/bin/sh
# Lightweight Android linker wrapper redirecting clang to ld.lld
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SELF_DIR/ld.lld" "$@"
WRAPPER
            chmod +x clang
        fi
    )

    # Patch ELF RUNPATH so all binaries find their shared libraries in $ORIGIN/../lib
    if command -v patchelf &>/dev/null; then
        log_info "Patching ELF RPATH to '\$ORIGIN/../lib' for standalone relocatability..."
        for bin in "${SYSROOT}"/bin/*; do
            if [ -f "$bin" ] && [ ! -L "$bin" ] && is_elf_file "$bin"; then
                patchelf --set-rpath '$ORIGIN/../lib' "$bin" 2>/dev/null || true
            fi
        done
        for lib in "${SYSROOT}"/lib/*.so*; do
            if [ -f "$lib" ] && [ ! -L "$lib" ] && is_elf_file "$lib"; then
                patchelf --set-rpath '$ORIGIN/../lib' "$lib" 2>/dev/null || true
            fi
        done
    else
        log_warn "patchelf not found; RUNPATH not modified (wrapper or LD_LIBRARY_PATH will be used)"
    fi

    log_success "Termux aarch64 toolchain unpacked and relocated successfully!"
    assemble_zip_packages
}

# ------------------------------------------------------------------------------
# 2. CROSS-COMPILE RUST-ANALYZER FROM SOURCE (VIA CARGO-NDK)
# ------------------------------------------------------------------------------
build_rust_analyzer_from_source() {
    log_info "Cross-compiling rust-analyzer from source for ${TARGET_TRIPLE} (API ${ANDROID_API})..."
    local RA_SRC="${BUILD_DIR}/rust-analyzer-src"
    mkdir -p "${BUILD_DIR}"

    if [ ! -d "${RA_SRC}" ]; then
        log_info "Cloning rust-lang/rust-analyzer..."
        git clone --depth 1 https://github.com/rust-lang/rust-analyzer.git "${RA_SRC}"
    else
        log_info "Updating rust-analyzer repository..."
        (cd "${RA_SRC}" && git pull --depth 1)
    fi

    log_info "Compiling rust-analyzer with cargo-ndk..."
    (
        cd "${RA_SRC}"
        cargo ndk -t arm64-v8a -P "${ANDROID_API}" build --release --bin rust-analyzer
    )

    local COMPILED_BIN="${RA_SRC}/target/${TARGET_TRIPLE}/release/rust-analyzer"
    if [ ! -f "$COMPILED_BIN" ]; then
        log_error "rust-analyzer compilation failed; binary not found at $COMPILED_BIN"
        exit 1
    fi

    mkdir -p "${OUTPUT_DIR}"
    local RA_STAGING="${BUILD_DIR}/ra_staging"
    rm -rf "${RA_STAGING}"
    mkdir -p "${RA_STAGING}/bin"
    cp "$COMPILED_BIN" "${RA_STAGING}/bin/rust-analyzer"
    chmod 755 "${RA_STAGING}/bin/rust-analyzer"

    log_info "Packaging rust_analyzer.zip..."
    (
        cd "${RA_STAGING}"
        create_zip "${OUTPUT_DIR}/rust_analyzer.zip" "bin/rust-analyzer"
    )
    log_success "Source-built rust_analyzer.zip created at: ${OUTPUT_DIR}/rust_analyzer.zip"
}

# ------------------------------------------------------------------------------
# 3. CROSS-COMPILE CARGO FROM SOURCE (VENDORED OPENSSL)
# ------------------------------------------------------------------------------
build_cargo_from_source() {
    log_info "Cross-compiling cargo from source for ${TARGET_TRIPLE} (API ${ANDROID_API})..."
    local CARGO_SRC="${BUILD_DIR}/cargo-src"
    mkdir -p "${BUILD_DIR}"

    if [ ! -d "${CARGO_SRC}" ]; then
        log_info "Cloning rust-lang/cargo..."
        git clone --depth 1 https://github.com/rust-lang/cargo.git "${CARGO_SRC}"
    else
        log_info "Updating cargo repository..."
        (cd "${CARGO_SRC}" && git pull --depth 1)
    fi

    log_info "Compiling cargo with cargo-ndk (vendored-openssl)..."
    (
        cd "${CARGO_SRC}"
        cargo ndk -t arm64-v8a -P "${ANDROID_API}" build --release --bin cargo --features vendored-openssl
    )

    local COMPILED_CARGO="${CARGO_SRC}/target/${TARGET_TRIPLE}/release/cargo"
    if [ ! -f "$COMPILED_CARGO" ]; then
        log_error "cargo compilation failed; binary not found at $COMPILED_CARGO"
        exit 1
    fi

    log_success "cargo compiled successfully: $COMPILED_CARGO"
}

# ------------------------------------------------------------------------------
# 4. ASSEMBLE RUSTDROID ZIP PACKAGES
# ------------------------------------------------------------------------------
assemble_zip_packages() {
    local SYSROOT="${BUILD_DIR}/sysroot"
    if [ ! -d "${SYSROOT}" ]; then
        log_error "Sysroot directory not found. Run fetch-all first."
        exit 1
    fi

    log_info "Assembling final distribution packages in ${OUTPUT_DIR}..."
    mkdir -p "${OUTPUT_DIR}"

    # Package 1: rust_aarch64.zip (rustc, cargo, sysroot, and shared libraries)
    log_info "Building rust_aarch64.zip..."
    (
        cd "${SYSROOT}"
        create_zip "${OUTPUT_DIR}/rust_aarch64.zip" \
            bin/rustc \
            bin/cargo \
            lib \
            etc/tls/cert.pem
    )

    # Package 2: rust_analyzer.zip
    log_info "Building rust_analyzer.zip..."
    (
        cd "${SYSROOT}"
        create_zip "${OUTPUT_DIR}/rust_analyzer.zip" \
            bin/rust-analyzer
    )

    # Package 3: clippy_fmt.zip
    log_info "Building clippy_fmt.zip..."
    (
        cd "${SYSROOT}"
        create_zip "${OUTPUT_DIR}/clippy_fmt.zip" \
            bin/rustfmt \
            bin/cargo-fmt \
            bin/clippy-driver \
            bin/cargo-clippy
    )

    # Package 4: linker_tools.zip
    log_info "Building linker_tools.zip..."
    (
        cd "${SYSROOT}"
        create_zip "${OUTPUT_DIR}/linker_tools.zip" \
            bin/lld \
            bin/ld.lld \
            bin/clang
    )

    log_success "=========================================================="
    log_success "All packages built successfully in: ${OUTPUT_DIR}"
    ls -lh "${OUTPUT_DIR}"/*.zip
    log_success "=========================================================="
}

# ------------------------------------------------------------------------------
# 5. PUSH DIRECTLY TO CONNECTED ANDROID DEVICE VIA ADB
# ------------------------------------------------------------------------------
push_to_device() {
    local SYSROOT="${BUILD_DIR}/sysroot"
    local TARGET_APP_DIR="/data/data/dev.masum.rustdroid/files/toolchain"

    log_info "Checking connected ADB devices..."
    local DEVICE
    DEVICE=$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')

    if [ -z "$DEVICE" ]; then
        log_error "No Android device found via adb. Connect your device with USB Debugging enabled."
        exit 1
    fi
    log_info "Target device detected: $DEVICE"

    if [ ! -d "$SYSROOT" ]; then
        log_error "Sysroot not found. Running fetch-all first..."
        fetch_and_repackage
    fi

    log_info "Pushing toolchain files to Android device..."
    # Attempt direct run-as push or push to temporary storage
    if adb shell "run-as dev.masum.rustdroid mkdir -p files/toolchain" 2>/dev/null; then
        log_info "Direct run-as access granted. Pushing toolchain..."
        adb push "${SYSROOT}/." /data/local/tmp/rustdroid_toolchain
        adb shell "run-as dev.masum.rustdroid cp -r /data/local/tmp/rustdroid_toolchain/* files/toolchain/"
        adb shell "run-as dev.masum.rustdroid chmod -R 755 files/toolchain/bin"
        adb shell "rm -rf /data/local/tmp/rustdroid_toolchain"
    else
        log_warn "run-as not permitted (release APK without debuggable). Pushing to /sdcard/Download/rustdroid_toolchain..."
        adb shell "mkdir -p /sdcard/Download/rustdroid_toolchain"
        adb push "${OUTPUT_DIR}/." /sdcard/Download/rustdroid_toolchain/
        log_info "Toolchain ZIPs pushed to /sdcard/Download/rustdroid_toolchain/"
        log_info "You can install them directly inside RustDroid via Toolchain Manager!"
    fi

    log_success "Device push completed!"
}

# ------------------------------------------------------------------------------
# 6. LOCAL HTTP SERVER WITH ADB REVERSE
# ------------------------------------------------------------------------------
serve_packages() {
    local PORT="${1:-8080}"
    log_info "Setting up adb reverse tcp:${PORT} tcp:${PORT}..."
    adb reverse "tcp:${PORT}" "tcp:${PORT}" 2>/dev/null || log_warn "adb reverse failed or no device attached."

    log_info "Serving toolchain ZIP files from ${OUTPUT_DIR} on http://127.0.0.1:${PORT}..."
    log_info "Android devices connected over USB can download packages from: http://127.0.0.1:${PORT}/rust_aarch64.zip"

    cd "${OUTPUT_DIR}"
    if command -v python3 &>/dev/null; then
        python3 -m http.server "${PORT}"
    else
        log_error "python3 is required to run the local HTTP server."
        exit 1
    fi
}

# ------------------------------------------------------------------------------
# MAIN DISPATCH
# ------------------------------------------------------------------------------
main() {
    check_prerequisites
    local CMD="${1:-fetch-all}"
    case "$CMD" in
        fetch-all)
            fetch_and_repackage
            ;;
        build-ra)
            build_rust_analyzer_from_source
            ;;
        build-cargo)
            build_cargo_from_source
            ;;
        package-zips)
            assemble_zip_packages
            ;;
        push-device)
            push_to_device
            ;;
        serve)
            serve_packages "${2:-8080}"
            ;;
        help|--help|-h)
            echo "Usage: $0 [fetch-all|build-ra|build-cargo|package-zips|push-device|serve [port]]"
            ;;
        *)
            log_error "Unknown command: $CMD"
            echo "Usage: $0 [fetch-all|build-ra|build-cargo|package-zips|push-device|serve [port]]"
            exit 1
            ;;
    esac
}

main "$@"
