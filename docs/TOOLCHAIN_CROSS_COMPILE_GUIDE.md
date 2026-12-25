# RustDroid Toolchain Cross-Compilation & Packaging Guide

This guide provides complete, production-grade instructions for cross-compiling, packaging, and deploying the complete Rust toolchain (`rustc`, `cargo`, `rust-analyzer`, `lld`, standard library sysroot, and linters) for **Android `aarch64` (ARM64-v8a)**.

> **Automated release pipeline.** The toolchain is also built and published by a
> GitHub Actions workflow (`Android Clang Toolchain Release`). It assembles the
> Clang/LLVM toolchain from the Termux `aarch64` packages, publishes the
> archives as a GitHub Release with a machine readable manifest, and the app
> downloads and verifies that release. See
> [`docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md`](file:///home/masum/Dev-Environment/Android/rustdroid/docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md)
> for the pipeline, the release contract and the app-side consumption.

---

## 1. Architecture & Android Realities

Compiling and running Rust code *on an Android device* differs fundamentally from desktop Linux:

| Aspect | Desktop Linux (x86_64 / aarch64) | Android (aarch64-linux-android) |
| :--- | :--- | :--- |
| **C Library** | GNU C Library (`glibc`) or `musl` | Google Bionic C library (`libc.so`) |
| **Filesystem Hierarchy** | `/usr/bin`, `/lib`, `/usr/lib` standard paths | **No** `/usr` or `/lib`. App private data is at `/data/data/<package_id>/files/` |
| **W^X Execution Policy** | Writable and executable permissions flexible | **Android 10+ strictly prohibits executing binaries from writable storage (`/sdcard/`, `/tmp`)**. Binaries must reside inside the app's internal `/data/data/<package_id>/files/` directory with `0755` permissions. |
| **Dynamic Linker** | `/lib64/ld-linux-x86-64.so.2` | `/system/bin/linker64` |
| **Linker on Device** | System `cc` / `ld` | Standalone `lld` (`ld.lld`) linked against Android Bionic |
| **SSL / CA Root Store** | `/etc/ssl/certs/ca-certificates.crt` | Handled via Android Java TrustStore. Native tools (`cargo`) require an explicit PEM bundle (`cacert.pem`). |

RustDroid's internal engine solves this by managing a relocatable sysroot in:
`/data/data/dev.masum.rustdroid/files/toolchain/`

---

## 2. Fast Path: Automated Script (`scripts/build_android_toolchain.sh`)

RustDroid includes an automated build and repackaging script located at [`scripts/build_android_toolchain.sh`](file:///home/masum/Dev-Environment/Android/rustdroid/scripts/build_android_toolchain.sh).

### Available Commands:

```bash
# 1. Download official verified aarch64 binaries, patch ELF RPATH to $ORIGIN/../lib, and produce ZIPs
./scripts/build_android_toolchain.sh fetch-all

# 2. Cross-compile rust-analyzer from source via cargo-ndk
./scripts/build_android_toolchain.sh build-ra

# 3. Cross-compile cargo from source with statically vendored OpenSSL
./scripts/build_android_toolchain.sh build-cargo

# 4. Push toolchain directly to connected Android phone via ADB
./scripts/build_android_toolchain.sh push-device

# 5. Spin up a local HTTP server + adb reverse tunnel for in-app downloads
./scripts/build_android_toolchain.sh serve 8080
```

### What `fetch-all` Does:
1. Queries the official Termux APT repository (`https://packages.termux.dev/apt/termux-main/`).
2. Downloads the exact Bionic-linked `.deb` packages for:
   - `rust` (`rustc`, `cargo`, `rustfmt`, `clippy-driver`, `cargo-clippy`)
   - `rust-std-aarch64-linux-android` (sysroot target libraries)
   - `rust-analyzer` (LSP daemon)
   - `lld` (LLVM linker `ld.lld`)
   - Supporting libraries (`libllvm`, `libc++`, `openssl`, `zlib`, `libandroid-execinfo`)
   - `ca-certificates` (for Cargo crates.io HTTPS)
3. Unpacks the `.deb` archives (`ar -x ... data.tar.xz`).
4. Reorganizes files into a standard structure:
   - `bin/`: Executables
   - `lib/`: Shared libraries (`.so`) and `rustlib/`
   - `etc/tls/cert.pem`: SSL certificates
5. **Relocates RPATH**: Uses `patchelf --set-rpath '$ORIGIN/../lib'` on every binary and shared library. This makes the toolchain completely relocatable without requiring Termux or hardcoded absolute paths.
6. Packages into the 4 modular ZIPs expected by RustDroid:
   - `build/toolchain_output/rust_aarch64.zip`
   - `build/toolchain_output/rust_analyzer.zip`
   - `build/toolchain_output/clippy_fmt.zip`
   - `build/toolchain_output/linker_tools.zip`

### The CI Path: `scripts/build_clang_toolchain.sh` + GitHub Actions

For a distributable toolchain, use the release pipeline instead of the local
script above. It is the path the app consumes.

| Piece | File |
| --- | --- |
| Workflow | [`.github/workflows/android_clang_toolchain.yml`](file:///home/masum/Dev-Environment/Android/rustdroid/.github/workflows/android_clang_toolchain.yml) — *Android Clang Toolchain Release* |
| Build script | [`scripts/build_clang_toolchain.sh`](file:///home/masum/Dev-Environment/Android/rustdroid/scripts/build_clang_toolchain.sh) |

The workflow checks out the repository, installs the build dependencies
(`binutils`, `file`, `patchelf`, `python3`, `unzip`, `xz-utils`, `zip`,
`zstd`), resolves the release coordinates (tag `clang-toolchain-v<version>`,
version `0.0.0-dev` by default, UTC timestamp), runs the build script, verifies
the payload and uploads it as the workflow artifact `clang-toolchain-release`.
For a tag push, or for a manual dispatch with `publish: true`, a second job
then creates the GitHub Release from that artifact. A version that is not a
clean `MAJOR.MINOR.PATCH` is published as a prerelease, which GitHub never
returns from `releases/latest`.

The same build runs locally with:

```bash
./scripts/build_clang_toolchain.sh all --with-rust --output-dir build/toolchain_release
```

The output directory contains the same archives as the script above **plus the
Clang/LLVM toolchain**, plus the manifest and the checksum list:

- `build/toolchain_release/clang_toolchain_aarch64.zip` — `clang`, `clang++`, `cc`, `c++`, `lld`, `ld.lld`, the `llvm-*` tools, the LLVM and libc++ shared libraries and the `lib/clang/<version>/include/` resource headers.
- `build/toolchain_release/rust_aarch64.zip`
- `build/toolchain_release/rust_analyzer.zip`
- `build/toolchain_release/clippy_fmt.zip`
- `build/toolchain_release/linker_tools.zip`
- `build/toolchain_release/toolchain-release.json` — the manifest that maps every file to a stable component id, its size, its SHA-256 digest, its install path and the components it depends on.
- `build/toolchain_release/SHA256SUMS` — the same digests in the `sha256sum` format.

All archives are rooted at the toolchain directory (`bin/…`, `lib/…` at the
archive root), so they can be extracted straight into `<files>/toolchain`.

The release contract, the publication steps and the app-side consumption are
documented in
[`docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md`](file:///home/masum/Dev-Environment/Android/rustdroid/docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md).

---

## 3. Pure Source Cross-Compilation Guide

If you prefer building every component directly from source code on your Linux development machine using the Android NDK, follow the steps below.

### 3.1 Host Prerequisites & Environment

Make sure you have installed:
- Rust host toolchain (`rustc`, `cargo` stable)
- Android NDK (r25c through r28)
- Target installed: `rustup target add aarch64-linux-android`
- `cargo-ndk`: `cargo install cargo-ndk`

Export environment variables:
```bash
export ANDROID_HOME="/path/to/android-sdk"
export ANDROID_NDK_ROOT="${ANDROID_HOME}/ndk/28.2.13676358" # Adjust your NDK version
export TOOLCHAIN="${ANDROID_NDK_ROOT}/toolchains/llvm/prebuilt/linux-x86_64"
export PATH="${TOOLCHAIN}/bin:${PATH}"

# Target triple & API level (API 24 = Android 7.0+)
export TARGET=aarch64-linux-android
export API=24
export CC="${TOOLCHAIN}/bin/${TARGET}${API}-clang"
export CXX="${TOOLCHAIN}/bin/${TARGET}${API}-clang++"
export AR="${TOOLCHAIN}/bin/llvm-ar"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="${CC}"
```

---

### 3.2 Cross-Compiling `rust-analyzer` from Source

`rust-analyzer` has zero external C shared library dependencies; it compiles natively against Android Bionic libc.

```bash
# 1. Clone repository
git clone --depth 1 https://github.com/rust-lang/rust-analyzer.git
cd rust-analyzer

# 2. Build for aarch64 Android via cargo-ndk
cargo ndk -t arm64-v8a -P 24 build --release --bin rust-analyzer

# 3. Strip binary to minimize APK/device footprint
${TOOLCHAIN}/bin/llvm-strip target/aarch64-linux-android/release/rust-analyzer

# 4. Package for RustDroid
mkdir -p staging/bin
cp target/aarch64-linux-android/release/rust-analyzer staging/bin/
cd staging
zip -9 ../rust_analyzer.zip bin/rust-analyzer
```

The resulting `rust-analyzer` binary is ~28 MB uncompressed and ~8 MB zipped.

---

### 3.3 Cross-Compiling `cargo` from Source

Cargo requires OpenSSL and Zlib. To produce a standalone binary that does not depend on system OpenSSL libraries, compile with the `vendored-openssl` feature:

```bash
# 1. Clone Cargo
git clone --depth 1 https://github.com/rust-lang/cargo.git
cd cargo

# 2. Build with vendored OpenSSL
cargo ndk -t arm64-v8a -P 24 build --release --bin cargo --features vendored-openssl

# 3. Strip binary
${TOOLCHAIN}/bin/llvm-strip target/aarch64-linux-android/release/cargo

# 4. Verify dependencies
readelf -d target/aarch64-linux-android/release/cargo | grep NEEDED
# Output should only show: libdl.so, libm.so, libc.so
```

---

### 3.4 Cross-Compiling `rustc` (The Rust Compiler)

Cross-compiling `rustc` itself for an Android host requires bootstrapping via Rust's build system (`x.py`).

1. **Clone the Rust compiler repository**:
   ```bash
   git clone --depth 1 --branch 1.85.0 https://github.com/rust-lang/rust.git
   cd rust
   ```

2. **Create `config.toml`**:
   ```toml
   [build]
   build = "x86_64-unknown-linux-gnu"
   host = ["aarch64-linux-android"]
   target = ["aarch64-linux-android"]
   extended = true
   tools = ["cargo", "rustfmt", "clippy"]

   [install]
   prefix = "/opt/rust-android"
   sysconfdir = "etc"

   [rust]
   channel = "stable"
   codegen-units = 1
   debug = false
   backtrace = true
   incremental = false

   [target.aarch64-linux-android]
   cc = "/path/to/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang"
   cxx = "/path/to/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang++"
   ar = "/path/to/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-ar"
   linker = "/path/to/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang"
   ```

3. **Execute Stage 2 bootstrap distribution**:
   ```bash
   ./x.py dist --stage 2 rustc cargo rust-std
   ```
   The generated tarballs will be located in `build/dist/`.

---

### 3.5 The Linker Story: Why `lld` is Essential

When `rustc` compiles code on the phone, it generates object files and invokes the linker. On desktop Linux, `rustc` invokes `cc` / `gcc`. On Android:
- Android does not ship `/usr/bin/cc`.
- RustDroid bundles `lld` (`ld.lld`).
- To make `cargo` and `rustc` use `ld.lld`, RustDroid auto-creates `.cargo/config.toml` in project workspaces:
  ```toml
  [target.aarch64-linux-android]
  linker = "/data/data/dev.masum.rustdroid/files/toolchain/bin/ld.lld"
  ```
  Alternatively, RustDroid includes a lightweight `clang` executable script that redirects all calls directly to `ld.lld`.

---

## 4. Deploying to the Android Device

### Option A: Direct Push via ADB (Developer Mode)

If your device is connected via USB with USB debugging enabled:

```bash
# Push extracted sysroot into app files directory
./scripts/build_android_toolchain.sh push-device
```

If `run-as` is restricted on your phone, push to device storage:
```bash
adb push build/toolchain_output/* /sdcard/Download/rustdroid_toolchain/
```

### Option B: Local HTTP Server (Developer Use Only)

1. Start the local server:
   ```bash
   ./scripts/build_android_toolchain.sh serve 8080
   ```
2. The script configures `adb reverse tcp:8080 tcp:8080`.
3. The packages are then reachable at `http://127.0.0.1:8080/`.

> **The app does not install from this URL any more.** The release client
> accepts `https://` URLs on `github.com` / `*.githubusercontent.com` only, so
> the local server is a convenient way to *inspect* the packages (or to push
> them to the device by hand), not a supported in-app source. Use option C for
> the in-app installation.

### Option C: GitHub Release (In-App Download)

The published release is the distribution path used in production. The app
queries the latest GitHub release of the configured repository, downloads the
assets listed in `toolchain-release.json`, verifies their SHA-256 digests and
installs them into `/data/data/dev.masum.rustdroid/files/toolchain/`. A
component that needs another one (`clippy_fmt` needs `rustc` and `rust_std`
in the `rustdroid-toolchain` release, `linker_tools` needs `clang_toolchain`)
is installed together with its dependency, and an asset without a published
digest is refused.

See [`docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md`](file:///home/masum/Dev-Environment/Android/rustdroid/docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md)
for the release layout, the manifest contract and the troubleshooting of the
release lookup.

---

## 5. Verifying the Installation on Device

Inside RustDroid:
1. Open the built-in **Terminal** tab.
2. Run the verification commands:
   ```bash
   rustc --version
   # Output: rustc 1.99.0 (or your compiled version)

   cargo --version
   # Output: cargo 1.99.0

   rust-analyzer --version
   # Output: rust-analyzer 2026-10-12
   ```
3. Test a compilation:
   ```bash
   cargo new hello_world
   cd hello_world
   cargo build
   cargo run
   ```

---

## 6. Troubleshooting & Gotchas

### Issue 1: `Permission denied` when running `rustc` or `cargo`
**Cause:** Attempting to execute binaries from `/sdcard/`, external storage, or `/data/local/tmp`. Android 10+ enforces W^X SELinux security rules.
**Fix:** The binaries MUST be located in the app's internal private directory:
`/data/data/dev.masum.rustdroid/files/toolchain/bin/` with `0755` permissions. RustDroid's archive installer applies `0755` automatically (ZIP and `tar.xz`).

### Issue 2: `CANNOT LINK EXECUTABLE "rustc": library "libLLVM-19.so" not found`
**Cause:** The dynamic linker cannot find shared libraries.
**Fix:** Ensure `patchelf --set-rpath '$ORIGIN/../lib'` was run during packaging (done automatically by `build_android_toolchain.sh` and by `build_clang_toolchain.sh`). As a fallback, RustDroid automatically adds `/data/data/dev.masum.rustdroid/files/toolchain/lib` to `LD_LIBRARY_PATH`.

### Issue 3: Cargo fails with `SSL certificate problem: unable to get local issuer certificate`
**Cause:** Android does not provide a standard `/etc/ssl/certs/ca-certificates.crt`.
**Fix:** RustDroid bundles `cacert.pem` in `toolchain/etc/tls/cert.pem` and sets:
`export SSL_CERT_FILE=/data/data/dev.masum.rustdroid/files/toolchain/etc/tls/cert.pem`
`export CARGO_HTTP_CAINFO=/data/data/dev.masum.rustdroid/files/toolchain/etc/tls/cert.pem`
during Cargo execution.
