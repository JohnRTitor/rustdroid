use {
    anyhow::{Context, Result},
    serde::{Deserialize, Serialize},
    std::{
        fs,
        path::{Path, PathBuf},
    },
};

use rustdroid_runtime::text::TextPosition;

use rustdroid_project::metadata::METADATA_DIR;

/// The file the editor workspace session is stored in.
pub const WORKSPACE_FILE: &str = "workspace.json";

/// The persisted editor session of a project.
///
/// It mirrors the project's `workspace.json`: the open files, the active one,
/// the cursor position and the expanded folders of the file tree, so that a
/// project reopens exactly where the user left it.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorkspaceState {
    /// Paths of the files that were open, in tab order.
    #[serde(default)]
    pub opened_files: Vec<String>,
    /// Path of the file that was active, if any.
    #[serde(default)]
    pub active_file: Option<String>,
    /// Cursor position of the active file (1-based).
    #[serde(default)]
    pub cursor: TextPosition,
    /// Directories that were expanded in the file tree.
    #[serde(default)]
    pub expanded_folders: Vec<String>,
}

/// Path of the workspace session file of a project.
#[must_use]
pub fn get_workspace_path(project_dir: &Path) -> PathBuf {
    project_dir.join(METADATA_DIR).join(WORKSPACE_FILE)
}

/// Persist the editor session of a project.
///
/// The metadata directory is created when it does not exist yet. The write is
/// atomic: the state is written to a sibling temporary file that is renamed
/// over the target, so an interrupted write never leaves a truncated
/// `workspace.json` behind.
///
/// # Errors
///
/// Returns an error when the metadata directory or the session file cannot be written.
pub fn save_workspace(project_dir: &Path, state: &WorkspaceState) -> Result<()> {
    let file_path = get_workspace_path(project_dir);
    let json = serde_json::to_string_pretty(state).context("Failed to serialize WorkspaceState")?;
    rustdroid_runtime::fs::atomic_write(&file_path, json.as_bytes())
        .with_context(|| format!("Failed to persist workspace to {}", file_path.display()))?;
    Ok(())
}

/// Load the persisted editor session of a project.
///
/// Returns `Ok(None)` when no session was saved yet or when the saved file is
/// malformed: a broken session must never keep the editor from opening.
///
/// # Errors
///
/// Returns an error when the saved session file exists but cannot be read.
pub fn load_workspace(project_dir: &Path) -> Result<Option<WorkspaceState>> {
    let file_path = get_workspace_path(project_dir);
    if !file_path.exists() {
        return Ok(None);
    }
    let content = fs::read_to_string(&file_path)
        .with_context(|| format!("Failed to read workspace file: {}", file_path.display()))?;
    Ok(serde_json::from_str::<WorkspaceState>(&content).ok())
}

/// Remove the persisted editor session of a project.
///
/// # Errors
///
/// Returns an error when the saved session file cannot be removed.
pub fn clear_workspace(project_dir: &Path) -> Result<()> {
    let file_path = get_workspace_path(project_dir);
    if file_path.exists() {
        fs::remove_file(&file_path)
            .with_context(|| format!("Failed to remove workspace file: {}", file_path.display()))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use {super::*, tempfile::tempdir};

    fn sample_state() -> WorkspaceState {
        WorkspaceState {
            opened_files: vec!["/p/src/main.rs".to_string(), "/p/Cargo.toml".to_string()],
            active_file: Some("/p/src/main.rs".to_string()),
            cursor: TextPosition::new(12, 5),
            expanded_folders: vec!["/p/src".to_string()],
        }
    }

    #[test]
    fn test_workspace_roundtrip() {
        let tmp = tempdir().unwrap();
        let state = sample_state();

        save_workspace(tmp.path(), &state).unwrap();
        assert!(get_workspace_path(tmp.path()).exists());

        let loaded = load_workspace(tmp.path()).unwrap();
        assert_eq!(loaded, Some(state));
    }

    #[test]
    fn test_load_missing_workspace_is_none() {
        let tmp = tempdir().unwrap();
        assert_eq!(load_workspace(tmp.path()).unwrap(), None);
    }

    #[test]
    fn test_malformed_workspace_is_ignored() {
        let tmp = tempdir().unwrap();
        let dir = tmp.path().join(METADATA_DIR);
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join(WORKSPACE_FILE), "{ not json").unwrap();

        assert_eq!(load_workspace(tmp.path()).unwrap(), None);
    }

    #[test]
    fn test_partial_workspace_uses_defaults() {
        let tmp = tempdir().unwrap();
        let dir = tmp.path().join(METADATA_DIR);
        fs::create_dir_all(&dir).unwrap();
        fs::write(
            dir.join(WORKSPACE_FILE),
            r#"{"opened_files":["/p/src/main.rs"]}"#,
        )
        .unwrap();

        let loaded = load_workspace(tmp.path()).unwrap().unwrap();
        assert_eq!(loaded.opened_files, vec!["/p/src/main.rs".to_string()]);
        assert_eq!(loaded.active_file, None);
        assert_eq!(loaded.cursor, TextPosition::new(0, 0));
    }

    #[test]
    fn test_clear_workspace() {
        let tmp = tempdir().unwrap();
        save_workspace(tmp.path(), &sample_state()).unwrap();

        clear_workspace(tmp.path()).unwrap();
        assert!(!get_workspace_path(tmp.path()).exists());
        assert_eq!(load_workspace(tmp.path()).unwrap(), None);
    }
}
