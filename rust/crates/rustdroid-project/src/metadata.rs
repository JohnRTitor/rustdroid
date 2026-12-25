use {
    super::models::{ProjectMetadata, ProjectType, RustEdition},
    anyhow::{Context, Result},
    chrono::Utc,
    std::{
        fs,
        path::{Path, PathBuf},
    },
};

/// The directory the metadata of a project is stored in.
pub const METADATA_DIR: &str = ".rustdroid";

const METADATA_FILE: &str = "metadata.json";

#[must_use]
pub fn get_metadata_path(project_dir: &Path) -> PathBuf {
    project_dir.join(METADATA_DIR).join(METADATA_FILE)
}

/// # Errors
///
/// Returns an error when the metadata cannot be serialised or written.
pub fn save_metadata(project_dir: &Path, metadata: &ProjectMetadata) -> Result<()> {
    let dir = project_dir.join(METADATA_DIR);
    if !dir.exists() {
        fs::create_dir_all(&dir)
            .with_context(|| format!("Failed to create directory: {}", dir.display()))?;
    }
    let file_path = dir.join(METADATA_FILE);
    let tmp_path = dir.join(format!("{METADATA_FILE}.tmp"));
    let json = serde_json::to_string_pretty(metadata)
        .context("Failed to serialize ProjectMetadata to JSON")?;
    fs::write(&tmp_path, json).with_context(|| {
        format!(
            "Failed to write temporary metadata to {}",
            tmp_path.display()
        )
    })?;
    fs::rename(&tmp_path, &file_path)
        .with_context(|| format!("Failed to commit metadata to {}", file_path.display()))?;
    Ok(())
}

/// # Errors
///
/// Returns an error when an existing metadata file cannot be read.
pub fn load_or_create_metadata(
    project_dir: &Path,
    default_name: &str,
    default_type: ProjectType,
    default_edition: RustEdition,
) -> Result<ProjectMetadata> {
    let file_path = get_metadata_path(project_dir);
    if file_path.exists() {
        let content = fs::read_to_string(&file_path)
            .with_context(|| format!("Failed to read metadata file: {}", file_path.display()))?;
        if let Ok(meta) = serde_json::from_str::<ProjectMetadata>(&content) {
            return Ok(meta);
        }
        // Preserve a corrupt metadata file for recovery instead of silently overwriting it.
        let backup = file_path.with_extension("json.corrupt");
        let _ = fs::copy(&file_path, &backup);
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

/// # Errors
///
/// Returns an error when the metadata cannot be loaded or written.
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
