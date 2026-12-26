use {
    super::models::{ProjectMetadata, ProjectType, RustEdition},
    anyhow::{Context, Result},
    chrono::Utc,
    rustdroid_store::{self as store, TABLE_METADATA},
    std::path::Path,
};

/// Legacy per-project metadata directory, kept so imports still skip it.
pub const METADATA_DIR: &str = ".rustdroid";

/// Persists `metadata` for `project_dir` in the central `redb` store.
///
/// Identical payloads skip the write transaction.
///
/// # Errors
///
/// Returns an error when the metadata cannot be serialized or persisted.
pub fn save_metadata(project_dir: &Path, metadata: &ProjectMetadata) -> Result<()> {
    let store = store::global_store().context("Failed to open project state store")?;
    let key = store::normalize_project_key(project_dir);
    let bytes = serde_json::to_vec(metadata).context("Failed to serialize ProjectMetadata")?;
    store
        .put_if_changed(TABLE_METADATA, &key, &bytes)
        .with_context(|| format!("Failed to persist metadata for {}", project_dir.display()))?;
    Ok(())
}

/// Loads `project_dir`'s metadata from the central `redb` store, creating and
/// persisting defaults when absent or malformed.
///
/// # Errors
///
/// Returns an error when the state store cannot be accessed.
pub fn load_or_create_metadata(
    project_dir: &Path,
    default_name: &str,
    default_type: ProjectType,
    default_edition: RustEdition,
) -> Result<ProjectMetadata> {
    let store = store::global_store().context("Failed to open project state store")?;
    let key = store::normalize_project_key(project_dir);
    if let Some(bytes) = store
        .get_bytes(TABLE_METADATA, &key)
        .with_context(|| format!("Failed to read metadata for {}", project_dir.display()))?
        && let Ok(meta) = serde_json::from_slice::<ProjectMetadata>(&bytes)
    {
        return Ok(meta);
    }

    let now = Utc::now().to_rfc3339();
    let meta = ProjectMetadata {
        name: default_name.to_string(),
        language: "Rust".to_string(),
        project_type: default_type,
        edition: default_edition,
        created_at: now.clone(),
        last_edited_at: now,
        pin: None,
        archived_at: None,
    };

    let _ = save_metadata(project_dir, &meta);
    Ok(meta)
}

/// Updates `last_edited_at` for `project_dir` to the current UTC timestamp.
///
/// # Errors
///
/// Returns an error when the metadata cannot be loaded or persisted.
pub fn update_last_edited(project_dir: &Path) -> Result<()> {
    let mut meta = load_or_create_metadata(
        project_dir,
        project_dir
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("project"),
        ProjectType::Binary,
        super::project_edition(project_dir),
    )?;
    meta.last_edited_at = Utc::now().to_rfc3339();
    save_metadata(project_dir, &meta)
}
