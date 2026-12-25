# Android Clang Toolchain Release

RustDroid needs a native `aarch64-linux-android` toolchain on the device. This
guide documents the pipeline that builds it, publishes it as a GitHub Release,
and how the app consumes that release.

| Component | File |
| --- | --- |
| CI workflow | [`.github/workflows/android_clang_toolchain.yml`](file:///home/masum/Dev-Environment/Android/rustdroid/.github/workflows/android_clang_toolchain.yml) |
| Build script | [`scripts/build_clang_toolchain.sh`](file:///home/masum/Dev-Environment/Android/rustdroid/scripts/build_clang_toolchain.sh) |
| Release client (Dart) | [`lib/features/toolchain/services/toolchain_release_service.dart`](file:///home/masum/Dev-Environment/Android/rustdroid/lib/features/toolchain/services/toolchain_release_service.dart) |
| Release model (Dart) | [`lib/features/toolchain/models/toolchain_release.dart`](file:///home/masum/Dev-Environment/Android/rustdroid/lib/features/toolchain/models/toolchain_release.dart) |
| Native installer (Rust) | [`rust/src/api/toolchain.rs`](file:///home/masum/Dev-Environment/Android/rustdroid/rust/src/api/toolchain.rs) and [`rust/crates/rustdroid-toolchain/src/manager.rs`](file:///home/masum/Dev-Environment/Android/rustdroid/rust/crates/rustdroid-toolchain/src/manager.rs) |

For the manual, source-based cross-compilation workflow (NDK, `cargo-ndk`,
`x.py` bootstrap) and the device deployment options, see
[`docs/TOOLCHAIN_CROSS_COMPILE_GUIDE.md`](file:///home/masum/Dev-Environment/Android/rustdroid/docs/TOOLCHAIN_CROSS_COMPILE_GUIDE.md).

---

## 1. Overview

The pipeline assembles a Clang/LLVM toolchain for `aarch64-linux-android` from
the official Termux `aarch64` packages and publishes it as a GitHub Release
that the app can consume directly.

What the produced toolchain is:

- **Bionic-linked.** The binaries come from the Termux `aarch64` repository, so
  they are linked against Android's Bionic C library and the Android dynamic
  loader (`/system/bin/linker64`) instead of glibc.
- **Relocatable.** Every ELF object is patched with
  `patchelf --set-rpath '$ORIGIN/../lib'`, so the shared libraries are found
  relative to the binary and no absolute Termux prefix is baked in.
- **Rooted at the toolchain directory.** Every archive stores its paths
  relative to the sysroot root (`bin/clang`, `lib/…`, `etc/tls/cert.pem`), so
  an archive can be extracted straight into `<files>/toolchain`.
- **Verified.** Every archive is hashed with SHA-256; the digests are published
  in `SHA256SUMS` and in the release manifest, and the app verifies them
  before anything is extracted.

The pipeline produces **five ZIP archives** plus two metadata files
(`toolchain-release.json` and `SHA256SUMS`). The manifest is the contract
between CI and the app: it maps every published file to a stable component id,
its size, its digest and its install path.

---

## 2. Quick start

### 2.1 Run the workflow from the GitHub UI

1. Open the repository on GitHub and go to **Actions**.
2. Select **Android Clang Toolchain Release** in the workflow list.
3. Click **Run workflow** and fill in the inputs:

   | Input | Type | Default | Meaning |
   | --- | --- | --- | --- |
   | `version` | string | `0.0.0-dev` | Release version recorded in the manifest and used to derive the tag (`clang-toolchain-v<version>`). A version that is not a clean `MAJOR.MINOR.PATCH` is published as a **prerelease**, which GitHub never returns from `releases/latest`. |
   | `publish` | boolean | `false` | Publish the build as a GitHub Release. `false` only builds and uploads the workflow artifact. |
   | `with_rust` | boolean | `true` | Also build the Rust packages (`rustc`, `cargo`, `rust-analyzer`, clippy/rustfmt). |

4. Start the run and watch the **Build the Clang toolchain** job.

The build job produces the payload, verifies it, and uploads it as the
workflow artifact `clang-toolchain-release` (kept for 2 days). The
**Publish the GitHub release** job then runs and creates the release — but
only when `publish` was set to `true`.

### 2.2 Publish from a tag

```bash
git tag clang-toolchain-v1.0.0
git push origin clang-toolchain-v1.0.0
```

A tag push matching `clang-toolchain-v*` triggers the workflow. The version is
derived from the tag (`clang-toolchain-v1.0.0` → `1.0.0`) and the release is
published automatically — the `publish` input does not apply to tag pushes.

### 2.3 When the workflow runs

| Trigger | What happens |
| --- | --- |
| `workflow_dispatch` | Manual run with the three inputs above. Publishes only when `publish` is `true`. |
| `push` on `clang-toolchain-v*` | Version and tag are taken from the pushed tag; publishes the release. |
| `pull_request` | Build and verification only, and only when the workflow file or one of the two build scripts changes. The publish job refuses to run. |
| `schedule` (weekly, `17 3 * * 1`) | Build and verification only. Verifies that the Termux packages are still available. The publish job does not run. |

The Rust packages are always included for tag pushes and scheduled runs; on a
manual run they can be turned off with `with_rust: false`.

### 2.4 What the publish job does

- Runs only for a tag push or a manual dispatch with `publish: true`.
- Refuses to publish from a pull request and refuses to publish from a forked
  repository.
- Downloads the `clang-toolchain-release` artifact.
- Generates the release notes from the manifest: the release name and version,
  the tag, the target and API level, the publication timestamp, and a table of
  every package with its file name, size and SHA-256 digest.
- Creates the release with `gh release create --target "${GITHUB_SHA}"`, so the
  tag points at the commit that actually produced the artifacts. If the tag
  already exists, the assets are refreshed with `gh release upload --clobber`
  and the notes are updated with `gh release edit`.
- Uploads every `*.zip` archive plus `toolchain-release.json` and `SHA256SUMS`.
- Marks the release as a **prerelease** unless the version is a clean
  `MAJOR.MINOR.PATCH`. A prerelease is never returned by `releases/latest`, so
  a development build can never replace the toolchain the devices install.

Publishing uses the automatic `GITHUB_TOKEN`; no repository secret has to be
configured. The release is always created in the repository that runs the
workflow.

---

## 3. Running it locally

### 3.1 Prerequisites

| Tool | Required | Used for |
| --- | --- | --- |
| `curl` | yes | Downloading the Termux package index and the `.deb` packages. |
| `ar` | yes | Unpacking the `.deb` containers. |
| `tar` | yes | Unpacking `data.tar.*` payloads. |
| `gzip` | yes | Decompressing `Packages.gz`. |
| `xz` | yes | Unpacking `data.tar.xz` Termux payloads. |
| `python3` | yes | Dependency resolution, archive creation fallback, manifest and checksum generation. |
| `zip` | no | Creates the archives; when it is missing, `python3` is used instead. |
| `unzip` | no | Only used to list archive contents; `python3` is used as a fallback. |
| `patchelf` | no | Patches the ELF `RUNPATH`. Without it the build still succeeds, but the binaries keep the Termux prefix and need `LD_LIBRARY_PATH` on the device. |

On Debian/Ubuntu:

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  binutils file patchelf python3 unzip xz-utils zip zstd
```

### 3.2 Build the whole payload

```bash
./scripts/build_clang_toolchain.sh all --with-rust --output-dir build/toolchain_release
```

This writes the archives, the manifest and the checksum list into
`build/toolchain_release`:

```bash
ls -lh build/toolchain_release
```

### 3.3 Sub-commands and flags

```bash
./scripts/build_clang_toolchain.sh <command> [options]
```

| Command | What it does |
| --- | --- |
| `fetch` | Downloads the Termux `aarch64` packages and unpacks them into the staging tree. |
| `package` | Normalizes the staging tree into a relocatable sysroot and writes the release ZIP archives. |
| `manifest` | Writes `toolchain-release.json` and `SHA256SUMS` into the output directory. It describes the archives of the **current** build, so it has to run after `package` in the same working directory. |
| `all` | `fetch` + `package` + `manifest`. This is the default when no command is given. |

| Flag | Default | Meaning |
| --- | --- | --- |
| `--with-rust` | off | Also fetch and package the Rust components. |
| `--output-dir DIR` | `build/toolchain_release` | Directory that receives the archives, the manifest and the checksums. |
| `--work-dir DIR` | `build/toolchain_build` | Directory used for the downloads and the staging trees. |
| `--version VERSION` | `0.0.0-dev` | Release version recorded in the manifest. |
| `--tag TAG` | `clang-toolchain-v<version>` | Release tag recorded in the manifest. |
| `--published-at ISO` | current UTC time | Publication timestamp recorded in the manifest. |
| `--repo-url URL` | `https://packages.termux.dev/apt/termux-main` | Base URL of the Termux package repository. Only `https://` URLs are accepted. |

### 3.4 What `fetch` does

- Reads the package index from
  `https://packages.termux.dev/apt/termux-main/dists/stable/main/binary-aarch64/Packages.gz`.
- Downloads the `.deb` files and unpacks them with `ar` + `tar`
  (`tar --no-same-owner --no-same-permissions`).
- **Verifies every `.deb` against the `SHA256:` and `Size:` entries of the
  package index** before it is unpacked. A mismatch aborts the build.
- `clang` and `lld` are **mandatory**: if either is missing from the index the
  build aborts. Any other package that no longer exists is skipped with a
  warning.
- With `--with-rust` it additionally fetches `rust`,
  `rust-std-aarch64-linux-android` and `rust-analyzer`.

### 3.5 What `package` does

- Normalizes the staged tree into a relocatable layout: `bin/`, `lib/`,
  `include/`, `share/` and `etc/tls/cert.pem`.
- Prunes the foreign `rustlib` targets (only `aarch64-linux-android` is kept)
  and dereferences the symlinks, because the on-device installer restores
  regular files only. The target standard library dylib stays in
  `lib/rustlib/<target>/lib/` **and** is copied to `lib/`, so both
  `rustc --print target-libdir` and the dynamic linker find it.
- Patches every ELF in `bin/` and every `lib/*.so*` with
  `patchelf --set-rpath '$ORIGIN/../lib'`. When `patchelf` is missing the build
  continues with a warning and the `RUNPATH` keeps the Termux prefix.
- Removes the archives of an earlier build from the output directory, so a
  stale archive can never end up in a release.
- Writes the five archives, each rooted at the toolchain directory.

### 3.6 What `manifest` does

Writes `toolchain-release.json` and `SHA256SUMS` into the output directory.
`SHA256SUMS` uses the `<sha256>  <file>` format, so it can be checked with
`sha256sum -c SHA256SUMS`. The manifest describes the archives of the current
build only; running `manifest` without a preceding `package` run fails with a
clear message.

---

## 4. Release layout

The payload published by the workflow contains the following files.

### 4.1 Archives

| File | Manifest id | Content |
| --- | --- | --- |
| `clang_toolchain_aarch64.zip` | `clang_toolchain` | `clang`, `clang++`, `cc`, `c++`, `lld`, `ld.lld`, the `llvm-*` tools, the LLVM and libc++ shared libraries, the clang resource headers in `lib/clang/<version>/include/`, and the CA bundle. |
| `rust_aarch64.zip` | `rust_aarch64` | `rustc`, `cargo`, the `aarch64-linux-android` standard library (`lib/rustlib`), the runtime libraries they need and the CA bundle. |
| `rust_analyzer.zip` | `rust_analyzer` | The `rust-analyzer` LSP daemon (`bin/rust-analyzer`). |
| `clippy_fmt.zip` | `clippy_fmt` | `rustfmt`, `cargo-fmt`, `clippy-driver` and `cargo-clippy`. |
| `linker_tools.zip` | `linker_tools` | The linker drivers `lld` and `ld.lld` (plus `clang`/`clang++` when they are staged). |

All archives are rooted at the toolchain directory: `bin/…`, `lib/…` and
`etc/tls/cert.pem` are at the archive root, so the archives can be extracted
straight into `<files>/toolchain`.

### 4.2 Metadata files

| File | Purpose |
| --- | --- |
| `toolchain-release.json` | The machine readable manifest: the contract between CI and the app (section 5). |
| `SHA256SUMS` | The same digests in the `sha256sum` format, for `sha256sum -c SHA256SUMS`. |

---

## 5. The manifest contract

`toolchain-release.json` is the contract between the pipeline that publishes the
release and the app that installs it. The app downloads it from the release,
merges its entries into the release assets, and uses the digest and the
install path of every component.

### 5.1 Schema

```json
{
  "schemaVersion": 1,
  "name": "RustDroid Android Clang Toolchain",
  "version": "1.0.0",
  "tag": "clang-toolchain-v1.0.0",
  "publishedAt": "2026-10-22T03:38:50Z",
  "target": "aarch64-linux-android",
  "androidApiLevel": 24,
  "assets": [
    {
      "id": "clang_toolchain",
      "name": "Clang & LLVM Toolchain (aarch64-android)",
      "file": "clang_toolchain_aarch64.zip",
      "sizeBytes": 116380883,
      "sha256": "<64 hex characters>",
      "installPath": "",
      "requires": [],
      "description": "clang, clang++, lld, LLVM runtime libraries and headers."
    }
  ]
}
```

### 5.2 Fields

| Field | Type | Meaning |
| --- | --- | --- |
| `schemaVersion` | number | Version of the manifest format. Currently `1`. |
| `name` | string | Human readable name of the release. |
| `version` | string | Release version. Taken from the workflow input, or derived from the pushed tag. |
| `tag` | string | Git tag of the release, `clang-toolchain-v<version>`. |
| `publishedAt` | string | Publication timestamp in ISO-8601 UTC (`YYYY-MM-DDTHH:MM:SSZ`). |
| `target` | string | Target triple of the toolchain, `aarch64-linux-android`. |
| `androidApiLevel` | number | Minimum Android API level of the toolchain, `24`. |
| `assets` | array | The published components, one entry per archive. |
| `assets[].id` | string | Stable component id (section 5.3). |
| `assets[].name` | string | Human readable name shown in the app. |
| `assets[].file` | string | File name of the published archive. This is the key the app matches against the GitHub asset list. |
| `assets[].sizeBytes` | number | Size of the published file in bytes. |
| `assets[].sha256` | string | Lowercase hex SHA-256 digest (64 characters) of the published file. |
| `assets[].installPath` | string | Relative sub directory the archive is unpacked into. Empty for the current archives (section 5.4). |
| `assets[].requires` | array of strings | Ids of the components that have to be installed **before** this one (section 5.3). |
| `assets[].description` | string | Short description of the component. |

### 5.3 Stable asset ids

The in-repo pipeline publishes these five component ids:

| Id | Archive | Requires |
| --- | --- | --- |
| `clang_toolchain` | `clang_toolchain_aarch64.zip` | – |
| `rust_aarch64` | `rust_aarch64.zip` | – |
| `rust_analyzer` | `rust_analyzer.zip` | – |
| `clippy_fmt` | `clippy_fmt.zip` | `rust_aarch64` |
| `linker_tools` | `linker_tools.zip` | `clang_toolchain` |

The app additionally knows the per-component ids of the `rustdroid-toolchain`
release (`rust_std`, `rustc`, `cargo`, `rust_analyzer`, `rust_src`,
`clippy_fmt`, `git_aarch64`, `shell_utils`, `curl_aarch64`, …); the complete
install order is `kEssentialToolchainAssetIds` in
[`lib/features/toolchain/models/toolchain_release.dart`](file:///home/masum/Dev-Environment/Android/rustdroid/lib/features/toolchain/models/toolchain_release.dart).

`clippy_fmt` and `linker_tools` are **not** self-contained: their binaries
need the shared libraries of another archive (`librustc_driver-*.so` for
clippy/rustfmt, `libLLVM.so` and `libc++_shared.so` for the linkers). The
`requires` list tells the app which components to install first; the app
installs them automatically before the component that needs them.

An archive of the in-repo pipeline that is not in this list is still published
and still described by the manifest, but the app does not install it: the
other published files (the manifest, `SHA256SUMS`, …) are metadata, not
installable components.

### 5.4 `installPath` semantics

`installPath` is the relative sub directory the archive is unpacked into,
relative to the toolchain directory. It is empty for all five archives,
because they are rooted at the toolchain directory: `bin/clang` in the archive
becomes `<files>/toolchain/bin/clang`. A future archive that ships a nested
directory would set `installPath` to that directory.

### 5.5 The checksum file

`SHA256SUMS` lists the same digests as the manifest, in the `sha256sum`
format:

```text
<sha256>  clang_toolchain_aarch64.zip
<sha256>  clippy_fmt.zip
<sha256>  linker_tools.zip
<sha256>  rust_aarch64.zip
<sha256>  rust_analyzer.zip
```

---

## 6. Consuming the release from the app

### 6.1 Pointing the app at a repository

The repository that hosts the releases is a compile-time constant with the
default `JohnRTitor/rustdroid-toolchain`:

```dart
const String kToolchainReleaseRepository = String.fromEnvironment(
  'RUSTDROID_TOOLCHAIN_REPO',
  defaultValue: 'JohnRTitor/rustdroid-toolchain',
);
```

Override it at build time to consume your own releases:

```bash
flutter build apk --dart-define=RUSTDROID_TOOLCHAIN_REPO=owner/repo
```

For a debug build:

```bash
flutter run --dart-define=RUSTDROID_TOOLCHAIN_REPO=owner/repo
```

The same values can be changed at runtime in **Settings → Advanced**: the
repository, a pinned release tag (the dropdown lists the published releases of
the repository), the toolchain install directory and whether the stored GitHub
token is sent with the API lookups. The Advanced field is pre-filled with the
build-time default; an explicit value is persisted in `settings.toml` and wins
over it, while an empty value keeps following the build-time default.

The slug must be `owner/repo`; the app queries
`https://api.github.com/repos/<owner>/<repo>/releases/latest` (or
`.../releases/tags/<tag>` when a tag is pinned). A slug that does not match
`owner/repo` is rejected before any request is made.

### 6.2 The lookup

`ToolchainReleaseService.fetchRelease()`:

- Requests `https://api.github.com/repos/<owner>/<repo>/releases/latest` (or
  `.../releases/tags/<tag>` when a tag is pinned) with
  the headers `Accept: application/vnd.github+json` and
  `X-GitHub-Api-Version: 2022-11-28`. An optional bearer token lifts the
  GitHub API rate limit and allows private repositories to be read. The token
  is only ever sent to `api.github.com` — never to an asset URL, because
  GitHub redirects asset downloads to a CDN.
- Downloads the `toolchain-release.json` asset of that release and merges its
  entries into the asset list, so every component carries its id, its expected
  digest, its description, its install path and its `requires` list. A missing
  or malformed manifest is not an error: the plain GitHub asset list is used
  instead, and the digests are recovered from the published `SHA256SUMS` file.
- Accepts only `https://` URLs on `github.com` and `*.githubusercontent.com`;
  every other URL is refused.
- Throws a `ToolchainReleaseException` when the release cannot be fetched or
  parsed.

The download itself is native: the FRB `download_toolchain_archive` stream
([`rust/src/api/toolchain.rs`](file:///home/masum/Dev-Environment/Android/rustdroid/rust/src/api/toolchain.rs))
drives [`download_archive`](file:///home/masum/Dev-Environment/Android/rustdroid/rust/crates/rustdroid-toolchain/src/downloader.rs),
which streams the asset to disk — the archive is never buffered in memory and
its SHA-256 digest is computed on the same bytes while they are written. It
reports the stage, the received bytes and the total size through
`ToolchainProgress`. The transfer writes to a temporary `.part` file next to
the destination, tagged with the expected digest, that
an interrupted download resumes with an HTTP `Range` request, renames it into
place when the transfer completed, aborts when the transfer outgrows the
allowed size, and removes the temporary file when the digest does not match.

### 6.3 The Toolchain Manager flow

The Toolchain Manager page
([`lib/features/toolchain/pages/toolchain_manager_page.dart`](file:///home/masum/Dev-Environment/Android/rustdroid/lib/features/toolchain/pages/toolchain_manager_page.dart),
reachable from **Settings → Toolchain Status → Manage**) shows the latest
release with its assets and the per-asset download progress. A single asset can
be installed, or all of them at once. The failures are reported in the UI:

| Failure | Message shown by the app |
| --- | --- |
| No release published for the repository | `GitHub release lookup failed: HTTP 404 (repository "owner/repo" has no published release)` |
| Access denied / invalid token | `GitHub release lookup failed: HTTP 401 (access to repository "owner/repo" was denied, check the API token)` |
| API rate limit exhausted | `GitHub release lookup failed: HTTP 429 (the GitHub API rate limit for repository "owner/repo" is exhausted)` |
| Offline / network error | `GitHub release lookup failed: <error>` |
| The release publishes no digest for the asset | `The release does not publish a checksum for <name>; refusing to install an unverified archive.` |
| A required component is missing from the release | `The release does not publish "<id>", which is required by <name>.` |
| The native installer is not available | `The native toolchain installer is not available on this device.` |
| Digest mismatch | The native installer aborts the installation and the error is shown. |

Behaviour worth knowing:

- **Components are installed in dependency order.** In the
  `rustdroid-toolchain` release, installing `clippy_fmt` installs `rustc` (and
  the `rust_std` it requires) first, and installing `linker_tools` installs
  `clang_toolchain` first. The in-repo pipeline still declares
  `clippy_fmt` → `rust_aarch64`.
- **Only one archive is extracted at a time.** The archives overlap in `lib/`
  and `etc/tls/cert.pem`, so the app serialises the installations.
- **An archive without a published digest is never installed.** The app refuses
  it before the download starts.
- **The progress bar is throttled.** The UI is rebuilt only when the
  displayed percentage changes, not on every network chunk.

### 6.4 Installation target

By default the toolchain is installed into the private files directory of the
app:

```text
/data/data/dev.masum.rustdroid/files/toolchain
```

The directory can be changed in **Settings → Advanced**. Only a directory
inside the private storage of the app is accepted: the installer merges the
archives into it, and Android 10+ forbids executing binaries from writable
shared storage such as `/sdcard` anyway. The configured directory is also
protected from the temporary cache clearing.

### 6.5 Integrity verification in the native installer

The app hands the downloaded archive to the native installer
(`installToolchainArchive({archivePath, targetDir, expectedSha256})` in
[`lib/src/rust/api/toolchain.dart`](file:///home/masum/Dev-Environment/Android/rustdroid/lib/src/rust/api/toolchain.dart),
implemented by `install_toolchain_archive` in
[`rust/src/api/toolchain.rs`](file:///home/masum/Dev-Environment/Android/rustdroid/rust/src/api/toolchain.rs)).
The installer accepts ZIP archives and `tar.xz` archives, the format is
detected from the content of the file. The `rustdroid-toolchain` release
publishes its components as `tar.xz` archives (`rust_std`, `rustc`, `cargo`,
`rust_analyzer`, `clippy_fmt`, `clang_toolchain`, `linker_tools`, …), the
in-repo pipeline still produces ZIP archives. It:

- **requires** a SHA-256 digest: an archive without one is refused;
- streams the archive from disk instead of loading it into memory, and hashes
  and extracts it through the **same** file handle;
- verifies the SHA-256 digest **before** extracting anything — a mismatch (or a
  malformed digest) aborts the installation without writing a single file;
- extracts into a staging directory inside the toolchain directory and merges
  it into place only when the whole archive was extracted successfully, so a
  failure **during the extraction** never leaves a half-written toolchain
  behind (a failure during the merge can — see section 9);
- rejects archive entries that escape the target directory (absolute paths,
  `..` components, entries written through a symbolic link);
- skips symbolic link and hard link entries;
- bounds the archive: at most 200 000 entries, 1 GiB per entry and 4 GiB in
  total;
- applies mode `0755` to the executables (files below a `bin` directory and
  shared libraries) and to the entries whose archived mode marks them as
  executable.

---

## 7. Verifying a download

Download the release assets:

```bash
gh release download clang-toolchain-v1.0.0 --dir ./toolchain_release
```

Verify every archive against the published digests:

```bash
cd toolchain_release
sha256sum -c SHA256SUMS
```

```text
clang_toolchain_aarch64.zip: OK
clippy_fmt.zip: OK
linker_tools.zip: OK
rust_aarch64.zip: OK
rust_analyzer.zip: OK
```

Inspect the content of an archive — `unzip -l` lists the entries with their
uncompressed sizes, `unzip -Z1` lists the names only:

```bash
unzip -Z1 clang_toolchain_aarch64.zip | head -20
```

```text
bin/clang
bin/clang++
bin/cc
bin/c++
bin/lld
bin/ld.lld
bin/llvm-ar
bin/llvm-config
...
lib/clang/<version>/include/stddef.h
...
etc/tls/cert.pem
```

The CI verification step checks that the archive contains `bin/clang` and the
clang resource headers, that the manifest parses as JSON and that
`sha256sum -c SHA256SUMS` passes. The same checks are worth running locally:

```bash
unzip -Z1 clang_toolchain_aarch64.zip | grep -qx 'bin/clang'
unzip -Z1 clang_toolchain_aarch64.zip | grep -q '^lib/clang/[0-9][0-9]*/include/'
python3 -m json.tool toolchain-release.json > /dev/null
sha256sum -c SHA256SUMS
```

---

## 8. Troubleshooting

### A Termux package is missing

```text
[WARN] Package 'openssl' is not available in the Termux repository index; skipping it.
```

The package was renamed or removed upstream. The build continues without it; the
resolved dependencies of the staged binaries are reported as
`Unresolved shared library dependency: …`.

```text
[ERROR] Required package 'clang' is missing from the Termux repository index (https://packages.termux.dev/apt/termux-main).
```

`clang` and `lld` are mandatory — the build aborts. This means the Termux
repository changed; check the package index at
`https://packages.termux.dev/apt/termux-main/dists/stable/main/binary-aarch64/Packages.gz`.

### `patchelf` is missing

```text
[WARN] patchelf is not installed; the ELF RUNPATH keeps the Termux prefix and LD_LIBRARY_PATH is required on device.
```

Install `patchelf` (`sudo apt-get install patchelf`) and rebuild. Without it the
binaries still work when the toolchain `lib` directory is exported in
`LD_LIBRARY_PATH`, but they are not relocatable.

### `sha256sum -c SHA256SUMS` fails

The digests do not match the files. The usual cause is a stale output
directory: an archive from an earlier build sitting next to the new ones. The
`package` step removes the archives of an earlier build, and the `manifest`
step only describes the archives of the current build, so a rebuild fixes it:

```bash
./scripts/build_clang_toolchain.sh all --with-rust --output-dir build/toolchain_release
```

A mismatch on a freshly downloaded file means the download was corrupted — retry
the download.

### The app refuses to install a component

```text
The release does not publish a checksum for Clang & LLVM Toolchain (aarch64-android); refusing to install an unverified archive.
```

The release did not publish a digest for that file — neither in the manifest
nor in `SHA256SUMS`. The app installs verified archives only. Check that the
release contains a `toolchain-release.json` with a `sha256` entry for the
component.

```text
The release does not publish "clang_toolchain", which is required by Linker Tools (aarch64-android).
```

The release is incomplete: the `requires` relation of a component points to a
component the release does not contain. Publish a complete release.

### The app reports "no published release" (HTTP 404)

```text
GitHub release lookup failed: HTTP 404 (repository "owner/repo" has no published release)
```

Either the repository slug is wrong (check the `--dart-define` override), or the
repository has no published release yet. A draft or a prerelease is **not**
returned by `releases/latest` — the workflow never creates one, but a release
created by hand as a draft is invisible to the app.

### The app reports an exhausted rate limit (HTTP 429)

```text
GitHub release lookup failed: HTTP 429 (the GitHub API rate limit for repository "owner/repo" is exhausted)
```

The unauthenticated GitHub API allows a limited number of requests per hour and
per IP. Supply a token to the release client (the `Authorization: Bearer …`
header is sent when a token is configured), or retry later.

### The release does not become the "latest" release

`releases/latest` returns the most recent release that is neither a draft nor a
prerelease. The workflow creates a **prerelease** for every version that is
not a clean `MAJOR.MINOR.PATCH`, so a development build never becomes the
latest release. Check that:

- the version was a clean `MAJOR.MINOR.PATCH` (`1.0.0`), otherwise the release
  is a prerelease and the app keeps using the previous one;
- the release was not marked as a prerelease or a draft in the GitHub UI;
- the release is in the repository that the app queries — the release is always
  created in the repository that runs the workflow;
- a release with a newer creation date exists — GitHub returns the most recent
  one, not the highest version.

### The publish job fails or is skipped

- The publish job only runs for a tag push or a manual dispatch with
  `publish: true`. It is skipped for pull requests and for the weekly
  scheduled run.
- It refuses to publish from a pull request and from a forked repository; that
  is intentional.
- The job needs `permissions: contents: write`, which the workflow requests for
  that job only. If the repository policy blocks the automatic
  `GITHUB_TOKEN`, the release cannot be created from the workflow.

### The build produced no release archives

```text
The build produced no release archives.
```

The output directory contains no `*.zip` file. Run the script with `all`
instead of `manifest` alone — `manifest` only writes the metadata for the
archives of the current build and refuses to run without a preceding
`package` run.

---

## 9. Security notes

- **HTTPS only, and only from GitHub.** The app fetches the release metadata
  from `https://api.github.com/...` and the assets from the GitHub release
  download URLs. Every asset URL is checked: a URL that is not `https://` or
  that points at a host other than `github.com` / `*.githubusercontent.com` is
  refused.
- **The API token never leaves `api.github.com`.** The bearer token is only
  attached to the API request; asset, manifest and checksum downloads are made
  without it, so it cannot be forwarded to the CDN that GitHub redirects to.
- **The digest is verified before extraction.** The native installer compares
  the archive against the SHA-256 digest published with the release *before* it
  unpacks anything, and refuses an archive for which no digest was published.
  A mismatch aborts the installation without writing a file.
- **What the digest does and does not guarantee.** It protects against a
  corrupted or truncated download and against a release that was replaced
  between the manifest lookup and the download (the digests of the two would
  no longer match). It is **not** a signature: the manifest is published by the
  same release as the archive, so it proves that the archive is the one the
  release describes, not that the publisher is trustworthy. Treat the
  repository that hosts the releases as the trust anchor, and pin the release
  tag when the threat model requires more.
- **The upstream packages are verified as well.** The build verifies every
  downloaded `.deb` against the `SHA256:` entry of the Termux package index
  before it is unpacked, so a corrupted or substituted package aborts the
  build. The index itself is fetched over HTTPS and is not signature
  verified — the trust anchor for the upstream packages is therefore the
  Termux repository and its TLS certificate, not a GPG signature.
- **Unsafe archive entries are rejected.** Absolute paths, `..` components and
  entries that would be written through a symbolic link abort the extraction
  (zip-slip protection), symbolic and hard link entries are skipped, and the
  number of entries and their total size are bounded.
- **A failed installation changes nothing** — with one exception: the archive is
  extracted into a staging directory, so a failure **during the extraction**
  leaves the toolchain directory untouched. A failure during the **merge** (the
  step that moves the extracted files into place) can leave the directory
  partially updated; in that case the staged files are **kept** and the error
  message names their location, so the installation can be completed manually.
- **Binaries are installed into the private app directory** with mode `0755`.
  The toolchain never lands on shared storage, which Android would refuse to
  execute anyway.
- **The pipeline uses the automatic `GITHUB_TOKEN`.** No long-lived secret is
  stored in the repository; the `contents: write` permission is requested only
  by the publish job, and the build job runs with `contents: read`. The
  third-party actions are pinned to a commit SHA.
- **Publishing is refused from untrusted contexts.** Pull requests and forks
  cannot publish a release, and the workflow inputs are passed to the shell
  through environment variables instead of being interpolated into the script
  text.
- **A development build never replaces the shipped toolchain.** Only a clean
  `MAJOR.MINOR.PATCH` version is published as a regular release; everything
  else is a prerelease, which GitHub never returns from `releases/latest`.
- **The digest computation uses the hardware SHA-2 extension on the device.**
  The Android build of the native backend enables the `asm` backend of the
  `sha2` crate, which uses the ARMv8 crypto extension when the CPU has it
  (every mid-range phone of the last years) and falls back to the portable
  implementation otherwise. The host build keeps the portable backend, so no
  additional dependency is needed for development.
