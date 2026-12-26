# Agent Guidelines & Repository Standards for RustDroid

> This document defines engineering rules, coding conventions, architectural patterns, and toolchain practices for all AI agents and contributors working on **RustDroid** (a Rust IDE for Android).

---

## 1. Project Philosophy & Core Architecture

RustDroid marries a high-performance **Rust backend** with a sleek, polished **Flutter frontend** using `flutter_rust_bridge` (FRB 2.x):

1. **Rust Backend (`rust/`)**: Owns all system interactions — process spawning, terminal PTY multiplexing, `rust-analyzer` JSON-RPC communication, Cargo command orchestration, file system operations and watching, project search, HTTP, and Git VCS via `git2`. The non-secret settings live in the Rust-owned `settings.toml`. The HTTP client of the core is the target for every network call; the small GitHub / device-flow / template-index JSON requests that still use `package:http` are a documented stopgap, migrating incrementally.
2. **Flutter Frontend (`lib/`)**: Owns presentation, interaction, gestures, virtual keyboards/symbol bars, and the native `code_forge` editor and `terminal_view` terminal. State is injected with Riverpod and navigation runs on `go_router`.
3. **Strict Separation of Concerns**: Flutter never directly manages OS processes or raw subprocess pipes; it communicates exclusively through typed FRB APIs defined in `rust/src/api/`. Secrets (GitHub tokens, SSH credentials) live in `flutter_secure_storage` (Android Keystore), never in `settings.toml` or the logs.

---

## 2. Rust Best Practices

### Workspace Layout (`rust/Cargo.toml`)

The Rust core is a Cargo workspace whose root package is `rustdroid_core`:

- `rustdroid-runtime` (`rust/crates/rustdroid-runtime`): `AppRuntimePaths`, `settings.toml`, the child-process `PATH`/`LD_LIBRARY_PATH` builders and the test-support helpers. It keeps zero heavy dependencies.
- `rustdroid-git` (`rust/crates/rustdroid-git`): pure leaf crate for `git2` and the structured diffs.
- `rustdroid-toolchain` (`rust/crates/rustdroid-toolchain`): toolchain download, install and query; depends on `rustdroid-runtime`.
- `rustdroid_core` (root, `rust/src`): the FRB surface and the IDE features (`build`, `editor`, `http`, `lsp`, `project`, `search`, `terminal`).
- `rust/exec_shim` is deliberately standalone and NOT a workspace member: it is a `no_std` interposer that needs `panic = "abort"`, which cannot coexist with the unwinding profile of `rustdroid_core`.

Run `cargo test --workspace`, `cargo clippy --workspace --all-targets` and `cargo fmt --all` from `rust/`, or `-p <crate>` for fast isolated checks.

The workspace MSRV is Rust 1.100, declared as `rust-version` in `rust/Cargo.toml` (`std::mem::DropGuard` requires it; `notify` 9 requires 1.91).

### Code Idioms & Safety

- **No Panic in Production**: Never use `.unwrap()` or `.expect()` in runtime paths. Always handle errors gracefully with `Result<T, E>`.
- **Error Handling Architecture**:
  - Use `thiserror` to define structured, strongly-typed error enums for domain modules (`ProjectError`, `LspError`, `TerminalError`).
  - Use `anyhow::Result` only for high-level command scripts or top-level application glue.
  - Return informative error descriptions across the FRB boundary so Flutter can present actionable user toasts or dialogs.
- **Async Runtime (Tokio)**:
  - Long-running async processes (LSP pipes, background build tasks) must use Tokio async streams.
  - CPU-intensive or blocking operations (ZIP compression, synchronous disk indexing) must be dispatched via `tokio::task::spawn_blocking`.
- **Resource Cleanup & RAII**:
  - Implement `Drop` for PTY sessions, LSP processes, and file locks to prevent orphan child processes on Android.
- **Android Target Considerations**:
  - Primary target is `aarch64-linux-android` (API 32+).
  - Never assume standard Linux filesystem hierarchies (`/usr`, `/tmp`, `/bin/sh`). Always honor `$FILES_DIR`, `$TMPDIR`, and Android's sandboxed storage paths.
  - In PTY sessions, set `TERM=xterm-256color` and configure `HOME` and `PREFIX` to the app's internal files directory.

### Flutter Rust Bridge (FRB 2.x) Conventions

- **Exposed APIs**: Place all bridge-accessible functions in `rust/src/api/`. Keep private implementation modules under `rust/src/project/`, `rust/src/lsp/`, etc.
- **Code Generation**: Whenever modifying `rust/src/api/`, regenerate the bridge glue using:
  ```bash
  flutter_rust_bridge_codegen generate
  ```
- **Zero-Copy & Streams**:
  - Use `flutter_rust_bridge::frb(sync)` for microsecond getters (e.g. checking status flags).
  - Use FRB `StreamSink` for continuous asynchronous events (terminal output bytes, LSP diagnostics, cargo build lines).
- **Opaque Pointers**: Wrap stateful handles (`TerminalSession`, `LspManager`) in FRB opaque types or session ID maps.

---

## 3. Flutter Best Practices

### Visual Design & Aesthetics

- **Material 3 with Premium Dark Aesthetic**:
  - RustDroid must look and feel like a modern, state-of-the-art developer tool. Default to curated dark palettes (`#0d1117`, `#161b22`, `#1e1e1e`, `#282c34`).
  - Use high-contrast, clean typography (`JetBrains Mono` for code/terminal, system sans-serif for UI labels).
  - Incorporate subtle micro-animations (tab switching transitions, loading state pulses, drawer slides).
  - Avoid generic, bright raw colors. Use tailored primary and accent colors matching the IDE themes.
- **Responsive Layout**:
  - Support both portrait mobile phone screens and landscape / split-screen tablet views.
  - Provide a collapsible drawer for project navigation and responsive modal bottom sheets for dialogs.

### Architecture & State Management

- **Directory Structure**:
  ```
  lib/
  ├── app/                # Riverpod providers, go_router routes, the app shell and the edge gesture guard
  ├── core/               # Theme tokens, bundled fonts, path/settings/secret services, Pigeon host APIs (platform/), JSON converters (utils/), shared widgets
  ├── features/           # Feature-sliced modules
  │   ├── home/           # Dashboard, welcome banner, quick action cards
  │   ├── projects/       # Project list, creation wizard, import dialogs
  │   ├── editor/         # code_forge editor, tabs, symbol bar, status footer, diff viewer, Markdown preview
  │   ├── terminal/       # terminal_view view, extra keys bar, settings dialog
  │   ├── git/            # Git status sheet, commit graph, clone dialog
  │   ├── github/         # GitHub hub and device login
  │   ├── toolchain/      # Toolchain catalog, release service, manager page
  │   ├── rest_client/    # REST API tester backed by the Rust HTTP client
  │   └── settings/       # IDE preferences, theme builder, Git config
  ├── l10n/               # app_en.arb and the generated localizations
  ├── src/rust/           # Auto-generated FRB bindings (DO NOT edit manually)
  └── main.dart           # Bootstrap: FRB, runtime paths, settings, ProviderScope
  ```
- **State Flow**:
  - Keep state localized to feature scopes; shared controllers are Riverpod providers in `lib/app/providers.dart`.
  - Never store raw file paths as string literals without path validation.
  - The directories of the app come from `AppPathsService` (and from `AppRuntimePaths` in Rust): never hardcode `/data/data/<package>/...`.
- **Riverpod Codegen**:
  - Every controller is a `@Riverpod(keepAlive: true)` `Notifier` (or `AsyncNotifier`) with an immutable state class generated by `@freezed` (or a hand-written immutable class with an equivalent `copyWith`): nullable fields are cleared with `copyWith(field: null)`, not with `clear*` flags. The generated `*.g.dart` and `*.freezed.dart` files (and the Pigeon-generated Kotlin `HostApis.g.kt`) are committed.
  - Widgets read state with `ref.watch(xProvider)` and call actions with `ref.read(xProvider.notifier)`. Never construct a controller ad hoc in a widget.
  - Platform and HTTP seams (clients, pickers, injected services) are providers that the tests override; a controller never takes them as constructor parameters.
  - A provider must not be mutated from `initState` or `build`: schedule the first load with `WidgetsBinding.instance.addPostFrameCallback`.
  - After changing an `@riverpod` declaration run `dart run build_runner build`.
- **Testing Layout**:
  - The `test/` tree mirrors the `lib/` path of the subject under test: a test for `lib/core/services/settings_store.dart` lives in `test/core/services/`, never under `test/features/`.
  - Feature-level grouped widget tests are allowed (one file may cover several widgets of a feature), but a `core/` subject must not be tested from a `features/` file.
  - Widget and page tests that are only exercised through their feature test are acceptable; controllers, models and services with real logic need their own test.

---

## 4. Nix Package Management & Tooling

Nix is available on this environment (`/run/current-system/sw/bin/nix`).

- **Package Acquisition**: You can use `nix-shell` or `nix shell` at any phase to acquire utilities, compilers, or analysis tools without modifying system state:
  ```bash
  # Examples:
  nix-shell -p apktool --run "apktool ..."
  nix-shell -p binutils --run "nm -D ..."
  nix-shell -p nodejs --run "npx ..."
  ```
- **Ephemerality**: Do not pollute permanent user paths with temporary scratch binaries. Run through `nix-shell -p` or place temporary artifacts in `<appDataDir>/brain/<conversation-id>/scratch/` or `/tmp`.

---

## 5. Repository Rules & Git Conventions

### Working Directory Hygiene

- **Committed Files**: Only track source code, assets, build scripts, configuration, and documentation in Git.
- **Preserve Comments**: Preserve all existing comments, docstrings, and license headers when refactoring.

### Commit Conventions

Follow the Conventional Commits specification:

- `feat(project): ...` — New user-facing feature
- `fix(editor): ...` — Bug fix
- `refactor(lsp): ...` — Code restructuring without behavior change
- `docs(plan): ...` — Documentation updates
- `chore(repo): ...` — Build, nix, or dependency adjustments

### Documentation & Communication Standards

- When referencing files in responses or documentation, use clickable markdown links with the `file://` scheme (e.g. `[agents.md](file:///home/example/Dev-Environment/Android/rustdroid/agents.md)`).
- Keep code clean, formatted, and verified before concluding each task phase.
