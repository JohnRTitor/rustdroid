use {
    super::models::{FileEntry, FileEntryKind},
    anyhow::{Context, Result, bail},
    std::{
        fs::{self, File},
        path::Path,
    },
};

#[must_use]
pub fn detect_language(file_name: &str) -> &'static str {
    let lower = file_name.to_lowercase();
    let extension = Path::new(&lower).extension().and_then(|ext| ext.to_str());
    match extension {
        Some("rs") => "rust",
        Some("toml") => "toml",
        Some("md") => "markdown",
        Some("json") => "json",
        Some("yaml" | "yml") => "yaml",
        Some("sh" | "bash") => "shell",
        Some("html" | "htm") => "html",
        Some("css") => "css",
        Some("js" | "mjs") => "javascript",
        Some("c" | "h") => "c",
        Some("cpp" | "hpp" | "cc") => "cpp",
        Some("xml") => "xml",
        _ => "plaintext",
    }
}

/// # Errors
///
/// Returns an error when `dir_path` does not exist, is not a directory or an entry cannot be read.
pub fn list_dir_tree(
    dir_path: &Path,
    current_depth: usize,
    max_depth: usize,
) -> Result<Vec<FileEntry>> {
    if !dir_path.exists() || !dir_path.is_dir() {
        bail!(
            "Path does not exist or is not a directory: {}",
            dir_path.display()
        );
    }

    let mut entries = Vec::new();
    let read_dir = fs::read_dir(dir_path)
        .with_context(|| format!("Failed to read directory: {}", dir_path.display()))?;

    for entry in read_dir.flatten() {
        let path = entry.path();
        let name = entry.file_name().to_string_lossy().to_string();

        // Skip build targets and internal VCS
        if name == "target" || name == ".git" {
            continue;
        }

        let kind = if path.is_dir() {
            let children = if current_depth < max_depth {
                list_dir_tree(&path, current_depth + 1, max_depth)?
            } else {
                Vec::new()
            };
            FileEntryKind::Dir { children }
        } else {
            let size_bytes = entry.metadata().map_or(0, |m| m.len());
            let extension = path.extension().map(|e| e.to_string_lossy().to_string());
            FileEntryKind::File {
                size_bytes,
                extension,
            }
        };

        entries.push(FileEntry {
            name,
            path: path.to_string_lossy().to_string(),
            kind,
        });
    }

    // Sort: directories first alphabetically, then files alphabetically
    entries.sort_by(|a, b| {
        matches!(b.kind, FileEntryKind::Dir { .. })
            .cmp(&matches!(a.kind, FileEntryKind::Dir { .. }))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });

    Ok(entries)
}

/// # Errors
///
/// Returns an error when the file does not exist or cannot be read as UTF-8 text.
pub fn read_file(file_path: &Path) -> Result<String> {
    if !file_path.exists() {
        bail!("File not found: {}", file_path.display());
    }
    fs::read_to_string(file_path)
        .with_context(|| format!("Failed to read file: {}", file_path.display()))
}

/// # Errors
///
/// Returns an error when the parent directory or the file cannot be written.
pub fn write_file(file_path: &Path, content: &str) -> Result<()> {
    if let Some(parent) = file_path.parent()
        && !parent.exists()
    {
        fs::create_dir_all(parent)?;
    }
    fs::write(file_path, content)
        .with_context(|| format!("Failed to write file: {}", file_path.display()))
}

/// # Errors
///
/// Returns an error when the file already exists or cannot be created.
pub fn create_file(file_path: &Path) -> Result<()> {
    if file_path.exists() {
        bail!("File already exists: {}", file_path.display());
    }
    if let Some(parent) = file_path.parent()
        && !parent.exists()
    {
        fs::create_dir_all(parent)?;
    }
    File::create(file_path)
        .with_context(|| format!("Failed to create file: {}", file_path.display()))?;
    Ok(())
}

/// # Errors
///
/// Returns an error when the directory already exists or cannot be created.
pub fn create_directory(dir_path: &Path) -> Result<()> {
    if dir_path.exists() {
        bail!("Directory already exists: {}", dir_path.display());
    }
    fs::create_dir_all(dir_path)
        .with_context(|| format!("Failed to create directory: {}", dir_path.display()))?;
    Ok(())
}

/// # Errors
///
/// Returns an error when the source is missing, the destination exists or the rename fails.
pub fn rename_path(old_path: &Path, new_path: &Path) -> Result<()> {
    if !old_path.exists() {
        bail!("Source path does not exist: {}", old_path.display());
    }
    if new_path.exists() {
        bail!("Destination path already exists: {}", new_path.display());
    }
    fs::rename(old_path, new_path).with_context(|| {
        format!(
            "Failed to rename {} to {}",
            old_path.display(),
            new_path.display()
        )
    })
}

/// # Errors
///
/// Returns an error when the path does not exist or cannot be deleted.
pub fn delete_path(path: &Path) -> Result<()> {
    if !path.exists() {
        bail!("Path does not exist: {}", path.display());
    }
    if path.is_dir() {
        fs::remove_dir_all(path)
            .with_context(|| format!("Failed to delete directory: {}", path.display()))?;
    } else {
        fs::remove_file(path)
            .with_context(|| format!("Failed to delete file: {}", path.display()))?;
    }
    Ok(())
}
