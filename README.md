# RustDroid

RustDroid is a Rust IDE for Android: a Flutter UI on top of a Rust backend, wired up with [`flutter_rust_bridge`](https://flutter-rust-bridge.dev) (FRB) 2.13.

The Rust backend provides project, editor, terminal, LSP (rust-analyzer), Cargo build, Git, and toolchain services. The Flutter layer provides the mobile IDE experience.

## Features

- **Project workflow:** create/open/import/export Rust projects (Binary/Library/Workspace), templates, recent projects, pin/archive, and Android storage-aware project roots.
- **Editor:** multi-tab CodeForge editor, file explorer, session restore, find/replace, go-to-line, command palette, markdown preview + TOC, and file viewer (text/image/hex/font/PDF handoff).
- **Rust language support:** rust-analyzer/LSP integration for diagnostics, completion, hover, formatting, go-to-definition/references, rename, symbols, quick fixes, and more (when toolchain/LSP are available).
- **Build & run:** Cargo build/check/test/clean/run with streaming output, diagnostics, and configurable run settings (`.rustdroid/run.json`).
- **Terminal:** integrated local PTY and SSH terminal tabs with extra keys, command history, and session controls.
- **Git:** built-in Git workspace for status/staging/commits/diffs/history/branches/remotes/sync/stash/tags/conflict resolution.
- **GitHub:** browse/search repos, sign in (device flow or PAT), and clone into a local project.
- **Toolchain manager:** install/update/remove on-device toolchain components from GitHub releases with checksum verification.
- **REST client & settings:** lightweight HTTP request tester and focused settings pages (appearance/editor/terminal/git/rust-analyzer/cargo/storage/advanced).

See [`docs/FEATURES.md`](docs/FEATURES.md) for the detailed feature guide.

## Quick start (on device)

1. Open RustDroid and create/import a project from **Home** or **Projects**.
2. Install the required toolchain components from **Toolchain Manager** (rustc/cargo/rust-analyzer as needed).
3. Open the project in the editor, edit code, then use **Build & Run** / Cargo actions.
4. Use the integrated **Terminal**, **Git**, **GitHub**, and **REST API** tools as needed.

Notes:
- Default projects are stored in an app-private projects directory; Android shared storage can be enabled in Settings (requires All files access).
- App settings are stored in TOML; secrets (PAT/SSH credentials) are stored in Android Keystore-backed secure storage.

## Layout

| Path                               | What it is                                                                          | Edit it? |
| ---------------------------------- | ----------------------------------------------------------------------------------- | -------- |
| `rust/src/api/`                    | The FRB surface. `flutter_rust_bridge.yaml` points `rust_input` at `crate::api`.   | yes      |
| `rust/crates/`                     | Rust workspace members (runtime, project, editor/search/build support, git, lsp-client, terminal, toolchain). | yes |
| `rust/src/frb_generated.rs`        | Generated Rust bindings.                                                            | no       |
| `lib/src/rust/`                    | Generated Dart bindings (`dart_output`). Committed.                                 | no       |
| `rust_builder/`                    | Cargokit: compiles the `cdylib` into the app. Vendored, with local patches (below).| rarely   |
| `scripts/build_exec_shim.sh`       | Builds the tiny `exec(2)` interposer used by the on-device terminal.                | rarely   |

The root crate of the workspace is `rustdroid_core`. Workspace members under
`rust/crates/` include `rustdroid-runtime`, `rustdroid-project`,
`rustdroid-git`, `rustdroid-toolchain`, `rustdroid-lsp-client`,
`rustdroid-terminal`, `rustdroid-search`, and `rustdroid-build`. The Flutter
plugin package of the same name lives in `rust_builder/`.

## Commands

```bash
# after editing rust/src/api/
flutter_rust_bridge_codegen generate

# run the app
flutter run

# Rust side
cd rust && cargo test --workspace && cargo clippy --workspace --all-targets -- -D warnings && cargo fmt --all --check

# Dart side
flutter analyze
flutter test

# after changing an @riverpod provider (lib/app/*.dart, feature providers)
dart run build_runner build
```

`flutter run` triggers the Cargokit Gradle step, which runs `cargo build` for
each Android ABI — the first build takes a few minutes.

## Android toolchain releases

The app installs a native `aarch64-linux-android` toolchain from GitHub
Releases published by
[`JohnRTitor/rustdroid-toolchain`](https://github.com/JohnRTitor/rustdroid-toolchain).
That repository owns the toolchain build/publish pipeline and the release
artifacts; this app consumes those releases.

At install time the app downloads the release manifest
(`toolchain-release.json`) and archives, verifies SHA-256 digests (from the
manifest/`SHA256SUMS`) before extraction, and unpacks components into
`<app files>/toolchain`. Component dependencies declared by the release (for
example a linker requiring the Clang toolchain, or clippy requiring rustc) are
installed with the component. Assets without a published digest are refused.

```bash
# point the app at a different release repository at build time
flutter build apk --dart-define=RUSTDROID_TOOLCHAIN_REPO=owner/repo
```

The repository (default `JohnRTitor/rustdroid-toolchain`), an optional pinned
release tag, the install directory, and whether the stored GitHub token is used
for lookups can also be changed at runtime in **Settings → Advanced**.

For toolchain build/release details and the release contract, see the
[`rustdroid-toolchain` repository](https://github.com/JohnRTitor/rustdroid-toolchain)
(its README and `docs/`).

## Tests

Two layers, because none of them covers what the others do:

- **Rust unit tests** (`rust/src/**` and `rust/crates/**`) — the Rust logic in
  isolation. Run them with `cargo test --workspace` from `rust/`.
- **Dart tests** (`test/`) — the Flutter UI and the Dart services. `flutter
  test` runs on the Dart VM, where there is no native library to load, so
  bridge-backed code is either not exercised or replaced by a fake in the
  tests.
