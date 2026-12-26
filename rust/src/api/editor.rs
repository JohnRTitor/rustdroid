pub use crate::editor::{
    hex_reader::HexPage,
    markdown_toc::MarkdownHeading,
    models::{EditorOpenFile, FileEntry, FileEntryKind},
    run_config::{LaunchMode, RunConfig, RunEnvVar, RunTarget},
    workspace::WorkspaceState,
};
use std::path::Path;

/// # Errors
///
/// Returns an error when the directory cannot be read.
pub async fn list_dir_tree(dir_path: String, max_depth: usize) -> Result<Vec<FileEntry>, String> {
    // The recursive listing reads the whole tree: it runs on the blocking
    // pool instead of occupying a bridge thread.
    tokio::task::spawn_blocking(move || {
        crate::editor::list_dir_tree(Path::new(&dir_path), 0, max_depth).map_err(|e| e.to_string())
    })
    .await
    .map_err(|e| e.to_string())?
}

/// The largest file [`read_file_bytes`] loads (16 MiB).
const MAX_READ_FILE_BYTES: u64 = 16 * 1024 * 1024;

/// # Errors
///
/// Returns an error when the file cannot be read as UTF-8 text.
pub fn read_file(file_path: String) -> Result<String, String> {
    crate::editor::read_file(Path::new(&file_path)).map_err(|e| e.to_string())
}

/// Reads the raw bytes of a file, up to [`MAX_READ_FILE_BYTES`].
///
/// Used by the file viewer to load SVG and font bytes through the Rust core
/// instead of `dart:io`. Larger files are refused so a preview cannot exhaust
/// the memory of the app.
///
/// # Errors
///
/// Returns an error when the file cannot be read or is too large.
pub async fn read_file_bytes(file_path: String) -> Result<Vec<u8>, String> {
    tokio::task::spawn_blocking(move || {
        let path = Path::new(&file_path);
        let metadata = std::fs::metadata(path)
            .map_err(|error| format!("Failed to read the file info: {error}"))?;
        if metadata.len() > MAX_READ_FILE_BYTES {
            return Err(format!(
                "The file is too large to preview ({} bytes, limit {MAX_READ_FILE_BYTES})",
                metadata.len()
            ));
        }
        std::fs::read(path).map_err(|error| format!("Failed to read the file: {error}"))
    })
    .await
    .map_err(|error| format!("The background task failed: {error}"))?
}

/// # Errors
///
/// Returns an error when the file cannot be written.
pub fn write_file(file_path: String, content: String) -> Result<(), String> {
    crate::editor::write_file(Path::new(&file_path), &content).map_err(|e| e.to_string())
}

/// # Errors
///
/// Returns an error when the file cannot be created.
pub fn create_file(file_path: String) -> Result<(), String> {
    crate::editor::create_file(Path::new(&file_path)).map_err(|e| e.to_string())
}

/// # Errors
///
/// Returns an error when the directory cannot be created.
pub fn create_directory(dir_path: String) -> Result<(), String> {
    crate::editor::create_directory(Path::new(&dir_path)).map_err(|e| e.to_string())
}

/// # Errors
///
/// Returns an error when the path cannot be renamed.
pub fn rename_path(old_path: String, new_path: String) -> Result<(), String> {
    crate::editor::rename_path(Path::new(&old_path), Path::new(&new_path))
        .map_err(|e| e.to_string())
}

/// # Errors
///
/// Returns an error when the path cannot be deleted.
pub fn delete_path(path: String) -> Result<(), String> {
    crate::editor::delete_path(Path::new(&path)).map_err(|e| e.to_string())
}

#[flutter_rust_bridge::frb(sync)]
pub fn detect_language(file_name: String) -> String {
    crate::editor::detect_language(&file_name).to_string()
}

/// Load the persisted editor session (open tabs, active file, cursor) of a
/// project. Returns `None` when no session was saved yet.
///
/// # Errors
///
/// Returns an error when the saved session cannot be read.
pub fn load_workspace(project_root: String) -> Result<Option<WorkspaceState>, String> {
    crate::editor::workspace::load_workspace(Path::new(&project_root)).map_err(|e| e.to_string())
}

/// Persist the editor session of a project.
///
/// # Errors
///
/// Returns an error when the session cannot be written.
pub fn save_workspace(project_root: String, state: WorkspaceState) -> Result<(), String> {
    crate::editor::workspace::save_workspace(Path::new(&project_root), &state)
        .map_err(|e| e.to_string())
}

/// Removes the persisted editor session of a project.
///
/// # Errors
///
/// Returns an error when the session cannot be removed.
pub fn clear_workspace(project_root: String) -> Result<(), String> {
    crate::editor::workspace::clear_workspace(Path::new(&project_root)).map_err(|e| e.to_string())
}

/// Removes the persisted editor session of every project.
///
/// Returns the number of project workspace entries that were cleared.
/// Project files, metadata, and run configurations are left untouched.
///
/// # Errors
///
/// Returns an error when the workspace state store cannot be updated.
pub fn clear_all_workspaces() -> Result<u64, String> {
    crate::editor::workspace::clear_all_workspaces().map_err(|e| e.to_string())
}

/// The IDE run configuration of a project (stored in `project_state.redb`).
///
/// It never duplicates the `[profile.*]` sections of `Cargo.toml`: it carries
/// the profile, the target, the features, the arguments and the environment
/// of a run. A missing file yields the defaults.
///
/// # Errors
///
/// Returns an error when the configuration cannot be read.
pub fn load_run_config(project_root: String) -> Result<RunConfig, String> {
    crate::editor::run_config::load(Path::new(&project_root)).map_err(|e| e.to_string())
}

/// Persists the IDE run configuration of a project.
///
/// # Errors
///
/// Returns an error when the configuration cannot be written.
pub fn save_run_config(project_root: String, config: RunConfig) -> Result<(), String> {
    crate::editor::run_config::save(Path::new(&project_root), &config).map_err(|e| e.to_string())
}

/// Removes the IDE run configuration of a project.
///
/// # Errors
///
/// Returns an error when the configuration cannot be removed.
pub fn clear_run_config(project_root: String) -> Result<(), String> {
    crate::editor::run_config::clear(Path::new(&project_root)).map_err(|e| e.to_string())
}

/// The Cargo arguments derived from a run configuration.
///
/// The profile is only included when `include_profile` is true: `cargo build`
/// and `cargo run` take it, while a launch command that already selects the
/// profile does not.
#[flutter_rust_bridge::frb(sync)]
#[must_use]
pub fn run_config_cargo_args(config: RunConfig, include_profile: bool) -> Vec<String> {
    config.cargo_args(include_profile)
}

/// The headings of a Markdown document, in document order.
///
/// The CommonMark/GFM parser handles the fenced code blocks and the setext
/// headings, so a `#` inside a code block is not a heading.
#[flutter_rust_bridge::frb(sync)]
pub fn markdown_toc(markdown: String) -> Vec<MarkdownHeading> {
    crate::editor::markdown_toc::extract_toc(&markdown)
}

/// Reads a window of a file for the hex viewer.
///
/// The offset is clamped to the end of the file and the window is truncated
/// there; the file itself is never loaded as a whole.
///
/// # Errors
///
/// Returns an error when the file cannot be read.
pub async fn read_hex_page(path: String, offset: u64, length: u32) -> Result<HexPage, String> {
    crate::editor::hex_reader::read_hex_page(&path, offset, length as usize)
        .await
        .map_err(|e| e.to_string())
}
