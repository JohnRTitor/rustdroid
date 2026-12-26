# RustDroid Features

RustDroid is a Rust IDE for Android. The app uses a Flutter UI with a Rust backend (via `flutter_rust_bridge`) for project, editor, terminal, LSP, build, Git, toolchain, and settings services.

This document describes the main user-facing features as implemented in the current codebase. It is intentionally practical (what the IDE can do) rather than a full internal API reference.

## App structure & navigation

- **Main shell:** bottom navigation with four tabs: **Home**, **Projects**, **Hub**, and **Settings**.
- **Full-screen workspaces:** editor/terminal/git/toolchain/REST/viewer routes are pushed above the shell for full workspace space.
- **Deep-link/restore-friendly routing:** routes carry state in query parameters (for example editor project path/name and initial files, terminal cwd/title/command, Git project path/tab, viewer path). Missing required route arguments show a fallback page with a “Go to Home” action.
- **Android integration:** shared/opened files from Android can be routed into the editor.

## Home

- **Dashboard:** project count, recent projects, and toolchain readiness/status (including rustc/LSP availability checks).
- **Quick actions:** create a new project, open terminal, clone a Git repo, and open the REST API tool.
- **Welcome/status UI:** optional welcome banner and status strip; theme/seasonal visual touches and mascot UI are part of the home experience.
- **Recent projects:** shows up to 5 non-archived projects and opens them in the editor.

## Projects & storage

### Project management

- **Create projects** with:
  - name validation
  - project type: **Binary**, **Library**, or **Workspace**
  - Rust edition: **2024** (default), **2021**, **2018**, **2015**
  - optional template selection
  - optional local Git repository initialization
- **Open projects** in the editor.
- **Import projects** from:
  - a folder (SAF picker)
  - a ZIP file (SAF picker / file path import flow)
- **Manage existing projects:** search/filter (All/Pinned/Archived), pin/unpin, archive/unarchive, delete (with confirmation), refresh.
- **Export/share:** export a project as ZIP and share via Android share flow.

### Project metadata & discovery

- Projects are discovered from the configured projects root by looking for directories containing `Cargo.toml`.
- Project metadata is stored in the central `project_state.redb` database under the app support directory (name/type/edition/timestamps/pin/archive state).
- Project lists are sorted by pinned state, then last edited time.

### Storage locations

- **Default projects root:** app-private `RustDroid/Projects` directory (platform-resolved).
- **Optional shared storage (Android):** `/storage/emulated/0/RustDroid/Projects` when enabled and “All files access” is granted.
- The app initializes runtime paths (projects root, support/cache/tmp, toolchain dir, CA bundle path) at startup.

## Templates & Hub

- **Hub** combines:
  - **Templates** (project templates)
  - **GitHub** (repo browse/clone flow)
- **Template catalog:**
  - built-in templates provided by the Rust backend
  - category filtering and search
  - template details (description/tags/files/project type)
  - “Use Template” opens project creation prefilled with the selected template
- **Remote template index sync (optional):** downloads a JSON template index (configurable URL, bounded/timeout-limited). Remote metadata can be merged into known templates. If sync fails, built-in templates remain usable.
- **Note:** remote template *archive* download is not implemented; remote entries are metadata/index based.

## Editor

### Workspace & tabs

- **Code editor workspace** for a project with:
  - multiple open tabs
  - dirty-state tracking
  - save current file / save all
  - close dirty-tab confirmation (Save / Discard / Cancel)
  - tab switching and reopen behavior
- **Session persistence:** open tabs, active file, cursor positions, and expanded folders are persisted (workspace session) and restored when reopening a project.
- **External files:** files opened from outside the app can be passed into the editor route.

### File explorer

- **Project file tree** with lazy loading for deeper directories.
- **File operations:** create file/folder, rename, move, delete (with confirmation).
- **Visibility controls:** hide/show dotfiles (persisted setting) and tree refresh.
- **Open behavior:** routes files to the appropriate view (text/editor, image/hex/font viewer, PDF external open, etc.).
- **Git-aware indicators:** file tree can show Git status badges (modified/added/untracked/conflicted/etc.) when the project is a Git repo.

### Editing features

- **CodeForge-based editor** with:
  - syntax highlighting (language-aware)
  - line numbers / gutter
  - code folding
  - word wrap toggle
  - active line indication
  - bracket matching / auto-close brackets (configurable)
  - undo/redo
  - find/replace panel
  - go to line
  - command palette
  - keyboard shortcuts (save/find/search/format/LSP actions/build actions, etc.)
- **Editor appearance controls:** theme selection, editor font size (including pinch zoom), mono font choice, and editor feature toggles from Settings.
- **Symbol/action bar (mobile-friendly):** quick access to common symbols and editor actions (undo/redo/format/complete/quick fix/definition/outline/find), with layout options.

### Markdown support

- **Markdown preview mode** for `.md` files (toggle from editor tab UI).
- **Preview rendering:** styled Markdown preview (no WebView).
- **Table of contents:** extracted from Markdown headings and shown in a TOC sheet for navigation.

## Language intelligence (Rust / rust-analyzer)

RustDroid integrates LSP features primarily for Rust editing (rust-analyzer).

- **LSP lifecycle & status:** start/restart/stop, status display, and error/status feedback in the editor.
- **Document sync:** open/change/save/close synchronization for Rust documents.
- **Diagnostics:** LSP diagnostics and build/compiler diagnostics surfaced in the editor UI (including problems/diagnostics views).
- **Editor intelligence features (when available/ready):**
  - code completions
  - hover information
  - quick fixes / code actions
  - formatting
  - go to definition
  - find references
  - rename symbol
  - document symbols / outline
  - signature help
  - document highlights
  - inlay hints
  - semantic tokens
- **Manual check:** rust-analyzer flycheck command is available from editor actions.

**Notes**
- LSP features are Rust-focused and depend on a working toolchain/rust-analyzer setup.
- Some LSP backend capabilities exist in the API surface; the UI documents/uses the features listed above based on current editor wiring.

## Search & navigation

- **In-file search/replace:** regex/case/whole-word options in the editor find panel.
- **Project search:** grep-style project text search with result navigation to file/line.
- **Quick Open:** fuzzy file-name/path search across project files.
- **Go to line:** jump directly to a line number.
- **Outline/symbol navigation:** jump to document symbols (LSP-backed for Rust).

## File viewer

The universal file viewer handles non-editor file viewing and some text/binary inspection tasks.

- **Type detection:** by extension and/or MIME sniffing.
- **Supported views/modes:**
  - image preview (with zoom/pan)
  - text view
  - SVG render/source view
  - hex/binary inspector (paged)
  - font preview (sample rendering)
  - PDF handoff (“open with another app”)
- **Text/hex toggle:** text files can be switched to hex inspection.

## Build & run

- **Cargo actions:** build (debug/release), run, check, test, clean (from editor/build flows).
- **Streaming output:** live build output and phase/progress updates.
- **Diagnostics:** build messages are parsed and surfaced as diagnostics/output.
- **Cancel build:** active streamed builds can be stopped.
- **Run configuration (central `project_state.redb` store):** configure profile, target, launch mode, features, args/env, and auto-save-before-run.
- **Run flow:** saves files (configurable), builds the selected target, then launches in the terminal flow (with Android-specific executable staging when needed).

## Terminal

- **Integrated terminal workspace** with multiple tabs.
- **Local PTY sessions** and **SSH sessions**.
- **Session controls:** create/close tabs, stop/restart, kill all sessions, resize handling.
- **Input helpers:** extra keys bar (ESC/TAB/CTRL/ALT/arrows/etc.), command bar/input mode, command history, copy/paste actions.
- **Directory helpers:** open terminal in a directory and jump to a directory.
- **Android/runtime integration:** terminal sessions run with app/toolchain environment setup; on Android, execution is adapted for app-data binaries and noexec/storage constraints.

## Git

RustDroid includes a built-in Git workspace (local Git operations backed by Rust/libgit2).

### Repository & status

- Initialize repository
- Refresh status / refresh all Git data
- Repository state awareness (normal/merge/rebase/cherry-pick/revert/etc.)
- Ahead/behind/upstream, staged/unstaged/untracked/conflicted counts/files

### Changes & commits

- Stage/unstage selected paths or all
- Discard changes (scoped)
- Hunk-level actions (stage/unstage/discard)
- Conflict resolution helpers (ours/theirs/mark resolved)
- Add path/pattern to `.gitignore`
- Commit composer with summary/body, amend support, and smart commit action

### Diff & history

- File diffs (staged/unstaged), commit diffs, stash diffs
- Structured worktree diff view
- Commit history with pagination, search, and branch/ref filters
- Commit details (metadata, stats/files, actions)

### Branches, sync, stash, tags

- Branch list/create/checkout/rename/delete/merge/set upstream
- Remote list/add/edit/delete/fetch
- Sync actions: fetch/fetch-prune, pull (ff-only/merge/rebase), push, push tags, force-push-with-lease
- Stash save/list/apply/pop/drop/diff
- Tag list/create/delete/push

### Git authentication notes

- Network Git operations accept optional username/PAT.
- The UI can reuse a stored GitHub PAT (from secure storage) when needed for sync operations.
- PATs are not written into project settings TOML.

## GitHub

- **Repo browsing:** list authenticated user repos and search public GitHub repositories.
- **Filters/search:** local filtering (all/public/private/forks) and text/language-oriented search.
- **Authentication:**
  - GitHub device-flow sign-in (when `GITHUB_CLIENT_ID` is configured at build time)
  - manual PAT sign-in
- **Clone handoff:** clone a selected repo via the Git clone dialog.
- **Scope:** GitHub integration is focused on repo discovery/auth/clone (not a full issues/PR/actions client).

## REST API tester

- **Built-in REST client page** for quick HTTP requests.
- **Methods:** GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS.
- **Request editor:** URL, headers, and body (for relevant methods).
- **Response view:** status/reason, elapsed time, body size, headers, pretty-printed JSON body when possible, copy body.
- **History:** in-memory request history (recent entries, deduplicated).
- **Limits/behavior:** response body is truncated to a safety limit (8 MiB) while total size is tracked.

## Toolchain management

- **Toolchain Manager UI** for viewing and managing on-device Rust toolchain components.
- **Capabilities:** install/update/remove components, view status/progress, manage cache/downloads.
- **Release source:** GitHub releases (default repository configurable; build-time default via `RUSTDROID_TOOLCHAIN_REPO`).
- **Runtime settings:** toolchain repo/tag/install dir and related options can be configured in Settings.
- **Safety/verification:** downloads are validated (HTTPS/GitHub source rules) and archives are checksum-verified before extraction/use.
- **Environment integration:** build/terminal/LSP flows use the managed toolchain paths.

## Settings

Settings are organized into focused pages.

- **Appearance:** theme, custom themes/accent color, UI font, editor font size, welcome banner.
- **Layout & sizing:** UI scale, editor/terminal bar layout and heights, handedness, status/footer visibility options.
- **Editor:** line numbers, folding, active line, bracket matching/auto-close, whitespace highlighting, autocomplete, word wrap, hide dotfiles, auto-save-before-run.
- **Terminal:** theme, font size, extra keys, cursor blink, path strip, default cwd/presets.
- **Git & GitHub:** commit author name/email, GitHub sign-in (device flow/PAT) and token management.
- **Rust & Cargo:** build/run cargo flags and environment-related options.
- **Language Server:** rust-analyzer/runtime, diagnostics, completion, inlay hints, imports, and related LSP tuning options.
- **Storage & Advanced:** temp cache cleanup, shared storage toggle, download parallelism, toolchain release overrides, settings export/import (TOML), runtime paths diagnostics.

### Settings storage

- App settings are stored in a TOML settings file (managed through the Rust backend).
- Secrets (such as GitHub PAT / OAuth token / SSH credentials) are stored in Android Keystore-backed secure storage, not in TOML settings.

## Platform, security, and diagnostics notes

- **Foreground service:** build/terminal background work integrates with an Android foreground service and supports a “stop all” action.
- **Permissions:** Android manifest includes network/storage/foreground-service/notification permissions; shared project storage depends on all-files access.
- **TLS/CA bundle:** the app provisions a CA bundle for Rust-side HTTP/Git/TLS use.
- **Logging:** the app keeps an in-memory log ring buffer for diagnostics/report formatting.
- **Localization:** localization infrastructure exists, but current shipped locale resources are English-only (`app_en.arb`).

## Data files RustDroid creates/uses (common)

- `project_state.redb` (app support directory) — single `redb` database holding per-project metadata, editor workspace/session state, and run configurations
- `settings.toml` (app config directory) — persisted app settings
- `.rustdroid-installed.json` / toolchain cache files (toolchain directory/support dir) — toolchain install/cache state
