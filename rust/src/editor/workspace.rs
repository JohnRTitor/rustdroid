use {
    anyhow::{Context, Result},
    rustdroid_runtime::text::TextPosition,
    rustdroid_store::{self as store, TABLE_WORKSPACE},
    serde::{Deserialize, Serialize},
    std::path::Path,
};

/// The persisted editor session of a project.
///
/// Stored in the central `project_state.redb` database: the open files, the
/// active one, the cursor position and the expanded folders of the file tree,
/// so that a project reopens where the user left it.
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

/// Persist the editor session of a project in the central `redb` store.
///
/// Identical payloads skip opening a write transaction.
///
/// # Errors
///
/// Returns an error when the session cannot be serialized or persisted.
pub fn save_workspace(project_dir: &Path, state: &WorkspaceState) -> Result<()> {
    let store = store::global_store().context("Failed to open project state store")?;
    let key = store::normalize_project_key(project_dir);
    let bytes = serde_json::to_vec(state).context("Failed to serialize WorkspaceState")?;
    store
        .put_if_changed(TABLE_WORKSPACE, &key, &bytes)
        .with_context(|| format!("Failed to persist workspace for {}", project_dir.display()))?;
    Ok(())
}

/// Load the persisted editor session of a project.
///
/// Returns `Ok(None)` when no session was saved yet or when the saved value is
/// malformed: a broken session must never keep the editor from opening.
///
/// # Errors
///
/// Returns an error when the state store cannot be read.
pub fn load_workspace(project_dir: &Path) -> Result<Option<WorkspaceState>> {
    let store = store::global_store().context("Failed to open project state store")?;
    let key = store::normalize_project_key(project_dir);
    let Some(bytes) = store
        .get_bytes(TABLE_WORKSPACE, &key)
        .with_context(|| format!("Failed to read workspace for {}", project_dir.display()))?
    else {
        return Ok(None);
    };
    Ok(serde_json::from_slice::<WorkspaceState>(&bytes).ok())
}

/// Remove the persisted editor session of a project.
///
/// # Errors
///
/// Returns an error when the state store cannot be updated.
pub fn clear_workspace(project_dir: &Path) -> Result<()> {
    let store = store::global_store().context("Failed to open project state store")?;
    let key = store::normalize_project_key(project_dir);
    store
        .delete_if_present(TABLE_WORKSPACE, &key)
        .with_context(|| format!("Failed to clear workspace for {}", project_dir.display()))?;
    Ok(())
}

/// Remove the persisted editor session of every project in one atomic write
/// transaction.
///
/// Returns the number of cleared project entries.
///
/// # Errors
///
/// Returns an error when the state store cannot be updated.
pub fn clear_all_workspaces() -> Result<u64> {
    let store = store::global_store().context("Failed to open project state store")?;
    store
        .clear_table(TABLE_WORKSPACE)
        .context("Failed to clear all workspaces")
}

#[cfg(test)]
mod tests {
    use {super::*, tempfile::tempdir};

    fn test_env() -> (tempfile::TempDir, store::test_support::TestStoreGuard) {
        let tmp = tempdir().unwrap();
        let guard = store::test_support::override_db_path(tmp.path().join("project_state.redb"));
        (tmp, guard)
    }

    fn sample_state() -> WorkspaceState {
        WorkspaceState {
            opened_files: vec!["/p/src/main.rs".to_string(), "/p/Cargo.toml".to_string()],
            active_file: Some("/p/src/main.rs".to_string()),
            cursor: TextPosition::new(12, 5),
            expanded_folders: vec!["/p/src".to_string()],
        }
    }

    #[test]
    fn test_workspace_roundtrip_without_dot_rustdroid() {
        let (tmp, _store) = test_env();
        let project = tmp.path().join("proj");
        std::fs::create_dir_all(&project).unwrap();
        let state = sample_state();

        save_workspace(&project, &state).unwrap();
        assert!(!project.join(".rustdroid").exists());

        let loaded = load_workspace(&project).unwrap();
        assert_eq!(loaded, Some(state));
    }

    #[test]
    fn test_load_missing_workspace_is_none() {
        let (tmp, _store) = test_env();
        assert_eq!(load_workspace(tmp.path()).unwrap(), None);
    }

    #[test]
    fn test_malformed_workspace_is_ignored() {
        let (tmp, _store) = test_env();
        let key = store::normalize_project_key(tmp.path());
        store::global_store()
            .unwrap()
            .put_if_changed(TABLE_WORKSPACE, &key, b"{ not json")
            .unwrap();

        assert_eq!(load_workspace(tmp.path()).unwrap(), None);
    }

    #[test]
    fn test_partial_workspace_uses_defaults() {
        let (tmp, _store) = test_env();
        let key = store::normalize_project_key(tmp.path());
        store::global_store()
            .unwrap()
            .put_if_changed(
                TABLE_WORKSPACE,
                &key,
                br#"{"opened_files":["/p/src/main.rs"]}"#,
            )
            .unwrap();

        let loaded = load_workspace(tmp.path()).unwrap().unwrap();
        assert_eq!(loaded.opened_files, vec!["/p/src/main.rs".to_string()]);
        assert_eq!(loaded.active_file, None);
        assert_eq!(loaded.cursor, TextPosition::new(0, 0));
    }

    #[test]
    fn test_clear_workspace_and_clear_all_workspaces() {
        let (tmp, _store) = test_env();
        let p1 = tmp.path().join("p1");
        let p2 = tmp.path().join("p2");
        let p3 = tmp.path().join("p3");
        std::fs::create_dir_all(&p1).unwrap();
        std::fs::create_dir_all(&p2).unwrap();
        std::fs::create_dir_all(&p3).unwrap();

        let state = sample_state();
        save_workspace(&p1, &state).unwrap();
        save_workspace(&p2, &state).unwrap();
        save_workspace(&p3, &state).unwrap();

        // Keep metadata and run config intact when clearing workspaces.
        let key1 = store::normalize_project_key(&p1);
        store::global_store()
            .unwrap()
            .put_if_changed(store::TABLE_METADATA, &key1, b"{\"name\":\"p1\"}")
            .unwrap();
        store::global_store()
            .unwrap()
            .put_if_changed(store::TABLE_RUN_CONFIG, &key1, b"{}")
            .unwrap();

        clear_workspace(&p1).unwrap();
        assert_eq!(load_workspace(&p1).unwrap(), None);
        assert_eq!(load_workspace(&p2).unwrap(), Some(state.clone()));

        assert_eq!(clear_all_workspaces().unwrap(), 2);
        assert_eq!(load_workspace(&p2).unwrap(), None);
        assert_eq!(load_workspace(&p3).unwrap(), None);
        assert_eq!(clear_all_workspaces().unwrap(), 0);

        assert!(
            store::global_store()
                .unwrap()
                .get_bytes(store::TABLE_METADATA, &key1)
                .unwrap()
                .is_some()
        );
        assert!(
            store::global_store()
                .unwrap()
                .get_bytes(store::TABLE_RUN_CONFIG, &key1)
                .unwrap()
                .is_some()
        );
    }
}
