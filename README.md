# rustdroid

RustDroid is a Rust IDE for Android: a Flutter user interface on top of a Rust
backend, wired up with
[`flutter_rust_bridge`](https://flutter-rust-bridge.dev) (FRB) 2.13. The
backend provides the project, editor, terminal, language server
(rust-analyzer), Cargo build, Git and toolchain services; the Flutter layer is
the UI.

## Layout

| Path                                            | What it is                                                                                        | Edit it? |
| ----------------------------------------------- | ------------------------------------------------------------------------------------------------- | -------- |
| `rust/src/api/`                                 | The FRB surface. `flutter_rust_bridge.yaml` points `rust_input` at `crate::api`.                  | yes      |
| `rust/crates/`                                  | The workspace members `rustdroid-runtime`, `rustdroid-git` and `rustdroid-toolchain`.             | yes      |
| `rust/src/frb_generated.rs`                     | Generated Rust bindings.                                                                          | no       |
| `lib/src/rust/`                                 | Generated Dart bindings (`dart_output`). Committed.                                               | no       |
| `rust_builder/`                                 | Cargokit: compiles the `cdylib` into the app. Vendored, with local patches (below).               | rarely   |
| `scripts/build_clang_toolchain.sh`              | Builds the `aarch64-linux-android` Clang/LLVM + Rust toolchain archives and the release manifest. | yes      |
| `.github/workflows/android_clang_toolchain.yml` | Publishes those archives as a GitHub Release the app can install.                                 | yes      |
| `docs/`                                         | The cross-compilation guide and the toolchain release guide.                                      | yes      |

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

The app installs a native `aarch64-linux-android` toolchain from a GitHub
Release. The `Android Clang Toolchain Release` workflow builds it, publishes it
with a machine readable manifest (`toolchain-release.json`) and SHA-256 checksums
(`SHA256SUMS`), and the app downloads, verifies and unpacks it into
`<app files>/toolchain`. Components that depend on another one (the linkers
need the Clang toolchain, clippy needs the Rust toolchain) are installed
together with it, and an asset without a published digest is refused.

```bash
# build the release payload locally (archives + manifest + checksums)
./scripts/build_clang_toolchain.sh all --with-rust --output-dir build/toolchain_release

# verify the archives against the published digests
cd build/toolchain_release && sha256sum -c SHA256SUMS

# publish a release by pushing a tag
git tag clang-toolchain-v1.0.0 && git push origin clang-toolchain-v1.0.0

# point the app at your own release repository at build time
flutter build apk --dart-define=RUSTDROID_TOOLCHAIN_REPO=owner/repo
```

The repository (default `JohnRTitor/rustdroid-toolchain`), a pinned release
tag, the install directory and whether the stored GitHub token is used for the
lookups can also be changed at runtime in **Settings → Advanced**.

Documentation:
[`docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md`](docs/ANDROID_CLANG_TOOLCHAIN_RELEASE.md)
(the pipeline, the release contract and the app-side consumption) and
[`docs/TOOLCHAIN_CROSS_COMPILE_GUIDE.md`](docs/TOOLCHAIN_CROSS_COMPILE_GUIDE.md)
(manual cross-compilation and device deployment).

## Tests

Two layers, because none of them covers what the others do:

- **Rust unit tests** (`rust/src/**` and `rust/crates/**`) — the Rust logic in
  isolation. Run them with `cargo test --workspace` from `rust/`.
- **Dart tests** (`test/`) — the Flutter UI and the Dart services. `flutter
test` runs on the Dart VM, where there is no native library to load, so
  bridge-backed code is either not exercised or replaced by a fake in the
  tests.
