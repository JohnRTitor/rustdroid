# RustDroid

RustDroid is a Rust IDE for Android: a Flutter user interface on top of a Rust
backend, wired up with
[`flutter_rust_bridge`](https://flutter-rust-bridge.dev) (FRB) 2.13. The
backend provides the project, editor, terminal, language server
(rust-analyzer), Cargo build, Git and toolchain services; the Flutter layer is
the UI.

## Layout

| Path                               | What it is                                                                          | Edit it? |
| ---------------------------------- | ----------------------------------------------------------------------------------- | -------- |
| `rust/src/api/`                    | The FRB surface. `flutter_rust_bridge.yaml` points `rust_input` at `crate::api`.   | yes      |
| `rust/crates/`                     | The workspace members `rustdroid-runtime`, `rustdroid-git` and `rustdroid-toolchain`. | yes   |
| `rust/src/frb_generated.rs`        | Generated Rust bindings.                                                            | no       |
| `lib/src/rust/`                    | Generated Dart bindings (`dart_output`). Committed.                                 | no       |
| `rust_builder/`                    | Cargokit: compiles the `cdylib` into the app. Vendored, with local patches (below).| rarely   |
| `scripts/build_exec_shim.sh`       | Builds the tiny `exec(2)` interposer used by the on-device terminal.                | rarely   |

The root crate of the workspace is `rustdroid_core`; the members under
`rust/crates/` are `rustdroid-runtime`, `rustdroid-git` and
`rustdroid-toolchain`. The Flutter plugin package of the same name lives in
`rust_builder/`.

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
