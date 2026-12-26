pub mod archive;
pub mod cargo_toml;
pub mod metadata;
pub mod models;
pub mod template;

use {
    anyhow::{Context, Result, bail},
    chrono::Utc,
    std::{fs, path::Path},
};

pub use {
    models::{
        ProjectDescriptor, ProjectInfo, ProjectMetadata, ProjectTemplateInfo, ProjectType,
        RustEdition,
    },
    template::project_templates,
};

/// The edition of the project on disk.
///
/// The manifest is the source of truth; the default edition is only the
/// fallback for a manifest that cannot be read.
fn project_edition(project_dir: &Path) -> RustEdition {
    cargo_toml::parse_cargo_toml(project_dir)
        .map_or_else(|_| RustEdition::default(), |info| info.edition)
}

/// # Errors
///
/// Returns an error when the name is empty, the directory already exists or the files cannot be written.
pub fn create_project(desc: &ProjectDescriptor) -> Result<ProjectInfo> {
    let trimmed_name = desc.name.trim();
    if trimmed_name.is_empty() {
        bail!("Project name cannot be empty");
    }
    if trimmed_name.starts_with('-')
        || trimmed_name == "."
        || trimmed_name == ".."
        || trimmed_name.contains(['/', '\\'])
    {
        bail!(
            "Invalid project name '{trimmed_name}': use a single folder name not starting with '-'"
        );
    }

    let parent_path = Path::new(&desc.parent_dir);
    if !parent_path.exists() {
        fs::create_dir_all(parent_path)
            .with_context(|| format!("Failed to create parent directory: {}", desc.parent_dir))?;
    }

    let project_dir = parent_path.join(trimmed_name);
    if project_dir.exists() {
        bail!(
            "A project or directory named '{}' already exists at this location",
            desc.name
        );
    }

    create_project_with_git_init(&project_dir, desc, |dir| {
        rustdroid_git::GitManager::init(dir)
    })
}

fn create_project_with_git_init(
    project_dir: &Path,
    desc: &ProjectDescriptor,
    init_git: impl FnOnce(&Path) -> Result<()>,
) -> Result<ProjectInfo> {
    fs::create_dir_all(project_dir).with_context(|| {
        format!(
            "Failed to create project directory: {}",
            project_dir.display()
        )
    })?;

    // Remove the newly created project directory if any later step fails
    // (for example, Git initialization), so no incomplete project lingers on
    // disk and appears after refreshing the project list.
    let cleanup = std::mem::DropGuard::new(project_dir.to_path_buf(), |dir| {
        if let Err(error) = fs::remove_dir_all(&dir) {
            tracing::warn!(
                path = %dir.display(),
                "failed to remove incomplete project directory: {error}"
            );
        }
    });

    // 1. Generate Cargo.toml and 2. scaffold the template files
    template::scaffold_project_files(project_dir, desc)?;

    // 3. Initialize Git if requested
    if desc.initialize_git {
        init_git(project_dir).context("Failed to initialize the Git repository")?;
    }

    // 4. Save metadata
    let now = Utc::now().to_rfc3339();
    let meta = ProjectMetadata {
        name: desc.name.clone(),
        language: "Rust".to_string(),
        project_type: desc.project_type,
        edition: desc.edition,
        created_at: now.clone(),
        last_edited_at: now.clone(),
        pin: None,
        archived_at: None,
    };
    metadata::save_metadata(project_dir, &meta)?;

    let info = get_project_info(project_dir)?;
    std::mem::DropGuard::dismiss(cleanup);
    Ok(info)
}

/// # Errors
///
/// Returns an error when the project does not exist or its manifest cannot be parsed.
pub fn get_project_info(project_dir: &Path) -> Result<ProjectInfo> {
    if !project_dir.exists() {
        bail!("Project path does not exist: {}", project_dir.display());
    }

    let cargo_info = cargo_toml::parse_cargo_toml(project_dir)?;
    let project_type = if cargo_info.is_workspace {
        ProjectType::Workspace
    } else if cargo_info.is_lib && !cargo_info.is_bin {
        ProjectType::Library
    } else {
        ProjectType::Binary
    };

    let meta = metadata::load_or_create_metadata(
        project_dir,
        &cargo_info.name,
        project_type,
        cargo_info.edition,
    )?;

    let id = project_dir.to_string_lossy().to_string();
    let target_binary = if cargo_info.is_bin {
        Some(cargo_info.name.clone())
    } else {
        None
    };

    Ok(ProjectInfo {
        id,
        path: project_dir.to_string_lossy().to_string(),
        metadata: meta,
        target_binary,
    })
}

/// # Errors
///
/// Returns an error when the root directory cannot be read.
pub fn list_projects(root_dir: &Path) -> Result<Vec<ProjectInfo>> {
    if !root_dir.exists() {
        return Ok(Vec::new());
    }

    let mut projects = Vec::new();
    let entries = fs::read_dir(root_dir)
        .with_context(|| format!("Failed to read root directory: {}", root_dir.display()))?;

    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir()
            && path.join("Cargo.toml").exists()
            && let Ok(info) = get_project_info(&path)
        {
            projects.push(info);
        }
    }

    // Sort: pinned first (descending pin order), then last edited (most recent first)
    projects.sort_by(|a, b| {
        b.metadata
            .pin
            .cmp(&a.metadata.pin)
            .then_with(|| b.metadata.last_edited_at.cmp(&a.metadata.last_edited_at))
    });

    Ok(projects)
}

/// # Errors
///
/// Returns an error when the source is not a Rust project or cannot be copied.
pub fn import_project_folder(source_dir: &Path, target_root: &Path) -> Result<ProjectInfo> {
    if !source_dir.exists() || !source_dir.is_dir() {
        bail!(
            "Source folder does not exist or is not a directory: {}",
            source_dir.display()
        );
    }

    let cargo_path = source_dir.join("Cargo.toml");
    if !cargo_path.exists() {
        bail!("Source directory is not a valid Rust project (missing Cargo.toml)");
    }

    let name = source_dir
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("imported_project");

    let dest_dir = target_root.join(name);
    if dest_dir.exists() {
        bail!("A project named '{name}' already exists in the target directory");
    }

    // The staged folder and the projects root live in the storage of the app:
    // the folder is moved instead of copied, which writes the project only
    // once. The copy is the fallback for the rare case that the two live on
    // different file systems.
    match fs::rename(source_dir, &dest_dir) {
        Ok(()) => remove_excluded_entries(&dest_dir),
        Err(error) if error.kind() == std::io::ErrorKind::CrossesDevices => {
            copy_dir_recursive(source_dir, &dest_dir)?;
        }
        Err(error) => {
            return Err(error).with_context(|| {
                format!(
                    "Failed to import the project folder: {}",
                    source_dir.display()
                )
            });
        }
    }

    // Ensure metadata is generated
    let _ = metadata::load_or_create_metadata(
        &dest_dir,
        name,
        ProjectType::Binary,
        project_edition(&dest_dir),
    );

    get_project_info(&dest_dir)
}

/// The entries of a project that are not part of an import.
///
/// The build artifacts, the git internals and the metadata of the app are
/// never imported: they belong to the machine the project was built on.
const EXCLUDED_ENTRIES: &[&str] = &["target", ".git", metadata::METADATA_DIR];

/// Remove the entries that are not part of an imported project.
fn remove_excluded_entries(project_dir: &Path) {
    for excluded in EXCLUDED_ENTRIES {
        let path = project_dir.join(excluded);
        if path.is_dir() {
            let _ = fs::remove_dir_all(&path);
        } else if path.exists() {
            let _ = fs::remove_file(&path);
        }
    }
}

fn copy_dir_recursive(src: &Path, dst: &Path) -> Result<()> {
    fs::create_dir_all(dst)?;
    for entry in fs::read_dir(src)? {
        let entry = entry?;
        let file_type = entry.file_type()?;
        let path = entry.path();
        let file_name = entry.file_name();
        let file_name_str = file_name.to_string_lossy();

        if EXCLUDED_ENTRIES.contains(&file_name_str.as_ref()) {
            continue;
        }

        let dest_child = dst.join(&file_name);
        if file_type.is_dir() {
            copy_dir_recursive(&path, &dest_child)?;
        } else {
            fs::copy(&path, &dest_child)?;
        }
    }
    Ok(())
}

/// Whether [directory] is a direct child of [root].
///
/// The directories that are removed after a failed import have to be inside
/// of the destination directory: an archive must never make the app delete a
/// directory outside of it.
fn is_direct_child_of(directory: &Path, root: &Path) -> bool {
    let Some(parent) = directory.parent() else {
        return false;
    };
    let Ok(canonical_parent) = parent.canonicalize() else {
        return false;
    };
    let Ok(canonical_root) = root.canonicalize() else {
        return false;
    };

    canonical_parent == canonical_root
}

/// # Errors
///
/// Returns an error when the archive is invalid or the project cannot be written.
pub fn import_project_zip(
    zip_bytes: &[u8],
    target_root: &Path,
    project_name: Option<&str>,
) -> Result<ProjectInfo> {
    let project_dir = archive::import_project_zip(zip_bytes, target_root, project_name)?;

    finish_imported_project(&project_dir, target_root, project_name)
}

/// Import a project from a ZIP archive that is already on the disk.
///
/// The archive is streamed from the file system, so that it never has to be
/// held in the memory of the app.
///
/// # Errors
///
/// Returns an error when the archive is invalid or the project cannot be written.
pub fn import_project_zip_from_path(
    zip_path: &Path,
    target_root: &Path,
    project_name: Option<&str>,
) -> Result<ProjectInfo> {
    let project_dir = archive::import_project_zip_from_path(zip_path, target_root, project_name)?;

    finish_imported_project(&project_dir, target_root, project_name)
}

/// The shared logic of the ZIP import: the extracted folder is checked, the
/// metadata is written and the information of the project is returned.
fn finish_imported_project(
    project_dir: &Path,
    target_root: &Path,
    project_name: Option<&str>,
) -> Result<ProjectInfo> {
    if !project_dir.join("Cargo.toml").exists() {
        // Cleanup if invalid. The directory is only removed when it is a
        // direct child of the destination root: the import must never delete
        // a directory outside of it.
        if is_direct_child_of(project_dir, target_root) {
            let _ = fs::remove_dir_all(project_dir);
        }
        bail!("The imported ZIP does not contain a valid Cargo.toml project");
    }

    let name = project_name.unwrap_or_else(|| {
        project_dir
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("project")
    });

    let mut meta = metadata::load_or_create_metadata(
        project_dir,
        name,
        ProjectType::Binary,
        project_edition(project_dir),
    )?;
    if let Some(explicit_name) = project_name {
        meta.name = explicit_name.to_string();
        metadata::save_metadata(project_dir, &meta)?;
    }

    get_project_info(project_dir)
}

/// # Errors
///
/// Returns an error when the project cannot be compressed.
pub fn export_project_zip(project_dir: &Path) -> Result<Vec<u8>> {
    archive::export_project_zip(project_dir)
}

/// # Errors
///
/// Returns an error when the metadata cannot be saved.
pub fn set_project_pinned(project_dir: &Path, is_pinned: bool) -> Result<ProjectInfo> {
    let mut meta = metadata::load_or_create_metadata(
        project_dir,
        "project",
        ProjectType::Binary,
        project_edition(project_dir),
    )?;
    meta.pin = if is_pinned {
        Some(meta.pin.unwrap_or(1))
    } else {
        None
    };
    metadata::save_metadata(project_dir, &meta)?;
    get_project_info(project_dir)
}

/// # Errors
///
/// Returns an error when the metadata cannot be saved.
pub fn set_project_archived(project_dir: &Path, is_archived: bool) -> Result<ProjectInfo> {
    let mut meta = metadata::load_or_create_metadata(
        project_dir,
        "project",
        ProjectType::Binary,
        project_edition(project_dir),
    )?;
    meta.archived_at = if is_archived {
        Some(Utc::now().to_rfc3339())
    } else {
        None
    };
    metadata::save_metadata(project_dir, &meta)?;
    get_project_info(project_dir)
}

/// # Errors
///
/// Returns an error when the project does not exist or cannot be removed.
pub fn delete_project(project_dir: &Path) -> Result<()> {
    if !project_dir.exists() {
        bail!(
            "Project directory does not exist: {}",
            project_dir.display()
        );
    }

    // The root of the file system is never a project: deleting it would take
    // the whole device with it.
    let canonical = project_dir
        .canonicalize()
        .unwrap_or_else(|_| project_dir.to_path_buf());
    if canonical.parent().is_none() {
        bail!(
            "Refusing to delete the root directory: {}",
            project_dir.display()
        );
    }

    let project_key = rustdroid_store::normalize_project_key(project_dir);

    fs::remove_dir_all(project_dir).with_context(|| {
        format!(
            "Failed to delete project directory: {}",
            project_dir.display()
        )
    })?;

    // Best-effort cleanup of the project's state across all redb tables.
    if let Ok(state_store) = rustdroid_store::global_store()
        && let Err(error) = state_store.remove_project_by_key(&project_key)
    {
        tracing::warn!(
            path = %project_dir.display(),
            "failed to remove project state from database: {error}"
        );
    }

    // Best-effort cleanup of any redirected Cargo target directory in the app
    // cache for shared-storage projects.
    if let Some(target_dir) = rustdroid_runtime::paths::cargo_target_dir_for(project_dir)
        && target_dir.exists()
        && let Err(error) = fs::remove_dir_all(&target_dir)
    {
        tracing::warn!(
            path = %target_dir.display(),
            "failed to remove redirected Cargo target directory: {error}"
        );
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use {super::*, tempfile::tempdir};

    fn test_env() -> (
        tempfile::TempDir,
        rustdroid_store::test_support::TestStoreGuard,
    ) {
        let tmp = tempdir().unwrap();
        let guard =
            rustdroid_store::test_support::override_db_path(tmp.path().join("project_state.redb"));
        (tmp, guard)
    }

    #[test]
    fn test_create_and_list_binary_project() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "hello_rustdroid".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: Some("Rustacean".to_string()),
            initialize_git: true,
            custom_template_id: None,
        };

        let info = create_project(&desc).unwrap();
        assert_eq!(info.metadata.name, "hello_rustdroid");
        assert_eq!(info.metadata.project_type, ProjectType::Binary);
        assert_eq!(info.metadata.edition, RustEdition::E2021);
        assert_eq!(info.target_binary, Some("hello_rustdroid".to_string()));

        let project_path = Path::new(&info.path);
        assert!(project_path.join("Cargo.toml").exists());
        assert!(project_path.join("src").join("main.rs").exists());
        assert!(project_path.join(".gitignore").exists());
        assert!(project_path.join(".git").exists());
        assert!(
            !project_path.join(metadata::METADATA_DIR).exists(),
            "creating a project must not create .rustdroid/"
        );

        // Verify list_projects sees it
        let list = list_projects(root).unwrap();
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].metadata.name, "hello_rustdroid");
    }

    #[test]
    fn test_create_library_project() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "my_lib".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Library,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: None,
        };

        let info = create_project(&desc).unwrap();
        assert_eq!(info.metadata.project_type, ProjectType::Library);
        assert_eq!(info.target_binary, None);

        let project_path = Path::new(&info.path);
        assert!(project_path.join("src").join("lib.rs").exists());
    }

    #[test]
    fn test_pin_and_archive_project() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "pin_test".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: None,
        };

        let info = create_project(&desc).unwrap();
        let p_path = Path::new(&info.path);

        assert!(!info.metadata.is_pinned());
        assert!(!info.metadata.is_archived());

        let pinned = set_project_pinned(p_path, true).unwrap();
        assert!(pinned.metadata.is_pinned());
        assert_eq!(pinned.metadata.pin, Some(1));

        let archived = set_project_archived(p_path, true).unwrap();
        assert!(archived.metadata.is_archived());
        assert!(archived.metadata.archived_at.is_some());

        let unpinned = set_project_pinned(p_path, false).unwrap();
        assert!(!unpinned.metadata.is_pinned());
        assert_eq!(unpinned.metadata.pin, None);

        let unarchived = set_project_archived(p_path, false).unwrap();
        assert!(!unarchived.metadata.is_archived());
        assert_eq!(unarchived.metadata.archived_at, None);
    }

    #[test]
    fn test_export_and_import_zip() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "zip_proj".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: None,
        };

        let info = create_project(&desc).unwrap();
        let p_path = Path::new(&info.path);

        // Export to zip
        let zip_bytes = export_project_zip(p_path).unwrap();
        assert!(!zip_bytes.is_empty());

        // Import to new location
        let import_root = tmp.path().join("imports");
        fs::create_dir_all(&import_root).unwrap();

        let imported_info =
            import_project_zip(&zip_bytes, &import_root, Some("imported_zip")).unwrap();
        assert_eq!(imported_info.metadata.name, "imported_zip");
        assert!(Path::new(&imported_info.path).join("Cargo.toml").exists());
        assert!(
            Path::new(&imported_info.path)
                .join("src")
                .join("main.rs")
                .exists()
        );
    }

    #[test]
    fn test_import_zip_from_path_reads_the_archive_from_the_disk() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "zip_from_path".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: None,
        };

        let info = create_project(&desc).unwrap();
        let zip_bytes = export_project_zip(Path::new(&info.path)).unwrap();

        let archive_path = root.join("archive.zip");
        fs::write(&archive_path, &zip_bytes).unwrap();

        let import_root = root.join("imports");
        fs::create_dir_all(&import_root).unwrap();

        let imported_info =
            import_project_zip_from_path(&archive_path, &import_root, Some("from_path")).unwrap();
        assert_eq!(imported_info.metadata.name, "from_path");
        assert_eq!(
            imported_info.path,
            import_root.join("from_path").to_string_lossy()
        );
        assert!(Path::new(&imported_info.path).join("Cargo.toml").exists());
        assert!(
            Path::new(&imported_info.path)
                .join("src")
                .join("main.rs")
                .exists()
        );
    }

    #[test]
    fn test_only_a_direct_child_of_the_root_may_be_removed() {
        let tmp = tempdir().unwrap();
        let root = tmp.path().join("projects");
        fs::create_dir_all(&root).unwrap();

        let child = root.join("imported");
        fs::create_dir_all(&child).unwrap();

        assert!(is_direct_child_of(&child, &root));
        // The root itself, the directories above it and the root of the file
        // system are never removed.
        assert!(!is_direct_child_of(&root, &root));
        assert!(!is_direct_child_of(tmp.path(), &root));
        assert!(!is_direct_child_of(Path::new("/"), &root));
    }

    #[test]
    fn test_an_invalid_archive_is_cleaned_up_inside_the_root() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();

        let import_root = root.join("imports");
        fs::create_dir_all(&import_root).unwrap();

        // An archive without a Cargo.toml is not a project: the folder that
        // was created for it is removed again.
        let mut buffer = Vec::new();
        {
            use std::io::Write;
            let mut zip = zip::ZipWriter::new(std::io::Cursor::new(&mut buffer));
            zip.start_file("readme.txt", zip::write::SimpleFileOptions::default())
                .unwrap();
            zip.write_all(b"no cargo project").unwrap();
            zip.finish().unwrap();
        }

        let error = import_project_zip(&buffer, &import_root, Some("not_a_project"))
            .expect_err("an archive without a Cargo.toml should be refused");
        assert!(error.to_string().contains("valid Cargo.toml"));

        // The folder of the failed import is gone, the root itself is still
        // there.
        assert!(!import_root.join("not_a_project").exists());
        assert!(import_root.exists());
    }

    #[test]
    fn test_import_project_folder_moves_the_staged_copy() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let source = root.join("staged");
        fs::create_dir_all(source.join("src")).unwrap();
        fs::write(source.join("Cargo.toml"), "[package]\nname = \"staged\"\n").unwrap();
        fs::write(source.join("src").join("main.rs"), "fn main() {}\n").unwrap();
        // The build artifacts and the git internals are not part of the
        // imported project.
        fs::create_dir_all(source.join("target")).unwrap();
        fs::write(source.join("target").join("artifact.o"), b"data").unwrap();
        fs::create_dir_all(source.join(".git")).unwrap();

        let target_root = root.join("projects");
        fs::create_dir_all(&target_root).unwrap();

        let info = import_project_folder(&source, &target_root).unwrap();

        assert_eq!(info.metadata.name, "staged");
        let imported = Path::new(&info.path);
        assert!(imported.join("Cargo.toml").exists());
        assert!(imported.join("src").join("main.rs").exists());
        assert!(!imported.join("target").exists());
        assert!(!imported.join(".git").exists());
    }

    #[test]
    fn test_delete_project() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "del_proj".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: None,
        };

        let info = create_project(&desc).unwrap();
        let p_path = Path::new(&info.path);
        assert!(p_path.exists());

        let key = rustdroid_store::normalize_project_key(p_path);
        let state_store = rustdroid_store::global_store().unwrap();
        state_store
            .put_if_changed(rustdroid_store::TABLE_WORKSPACE, &key, b"{}")
            .unwrap();
        state_store
            .put_if_changed(rustdroid_store::TABLE_RUN_CONFIG, &key, b"{}")
            .unwrap();

        delete_project(p_path).unwrap();
        assert!(!p_path.exists());
        assert_eq!(
            state_store
                .get_bytes(rustdroid_store::TABLE_METADATA, &key)
                .unwrap(),
            None
        );
        assert_eq!(
            state_store
                .get_bytes(rustdroid_store::TABLE_WORKSPACE, &key)
                .unwrap(),
            None
        );
        assert_eq!(
            state_store
                .get_bytes(rustdroid_store::TABLE_RUN_CONFIG, &key)
                .unwrap(),
            None
        );
    }

    #[test]
    fn test_delete_project_refuses_the_root_directory() {
        let error = delete_project(Path::new("/")).expect_err("the root must not be deleted");
        assert!(
            error
                .to_string()
                .contains("Refusing to delete the root directory")
        );
    }

    #[test]
    fn test_project_template_catalog() {
        let templates = project_templates();

        let ids: Vec<&str> = templates.iter().map(|t| t.id.as_str()).collect();
        assert_eq!(
            ids,
            vec![
                "cli_binary",
                "library",
                "wasm32",
                "tokio_async",
                "bevy_game",
                "no_std"
            ]
        );

        let expected: Vec<(&str, &str, ProjectType)> = vec![
            ("cli_binary", "Console & Core", ProjectType::Binary),
            ("library", "Architecture & OOP", ProjectType::Library),
            ("wasm32", "Build Systems", ProjectType::Library),
            ("tokio_async", "Architecture & OOP", ProjectType::Binary),
            ("bevy_game", "Build Systems", ProjectType::Binary),
            ("no_std", "Embedded & Systems", ProjectType::Binary),
        ];

        for (template, (id, category, project_type)) in templates.iter().zip(expected) {
            assert_eq!(template.id, id);
            assert_eq!(template.category, category);
            assert_eq!(template.project_type, project_type);
            assert_eq!(template.author, "RustDroid");
            assert!(!template.name.is_empty());
            assert!(!template.description.is_empty());
            assert!(!template.tags.is_empty());
            assert!(!template.files.is_empty());
        }
    }

    #[test]
    fn test_scaffold_wasm32_template() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        // The template writes a library, so the catalog declares a library.
        let template = project_templates()
            .into_iter()
            .find(|template| template.id == "wasm32")
            .expect("the wasm32 template should be in the catalog");
        assert_eq!(template.project_type, ProjectType::Library);

        let desc = ProjectDescriptor {
            name: "wasm_demo".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: template.project_type,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: Some("wasm32".to_string()),
        };

        let info = create_project(&desc).unwrap();
        let project_path = Path::new(&info.path);

        // The created project reports the type of the catalog.
        assert_eq!(info.metadata.project_type, ProjectType::Library);
        assert_eq!(info.metadata.project_type, template.project_type);
        assert_eq!(info.target_binary, None);

        let cargo_toml = fs::read_to_string(project_path.join("Cargo.toml")).unwrap();
        assert!(cargo_toml.contains("crate-type"));
        assert!(cargo_toml.contains("cdylib"));

        let lib_rs = fs::read_to_string(project_path.join("src").join("lib.rs")).unwrap();
        assert!(lib_rs.contains("pub fn"));
        assert!(!project_path.join("src").join("main.rs").exists());
    }

    #[test]
    fn test_the_created_project_matches_the_type_of_the_catalog() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        for template in project_templates() {
            let desc = ProjectDescriptor {
                name: format!("{}_project", template.id),
                parent_dir: root.to_string_lossy().to_string(),
                project_type: template.project_type,
                edition: RustEdition::E2021,
                author: None,
                initialize_git: false,
                custom_template_id: Some(template.id.clone()),
            };

            let info = create_project(&desc).unwrap();

            assert_eq!(
                info.metadata.project_type, template.project_type,
                "the project of the template '{}' has another type than the catalog",
                template.id
            );
        }
    }

    #[test]
    fn test_scaffold_no_std_template() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "firmware".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: Some("no_std".to_string()),
        };

        let info = create_project(&desc).unwrap();
        let project_path = Path::new(&info.path);

        let main_rs = fs::read_to_string(project_path.join("src").join("main.rs")).unwrap();
        assert!(main_rs.contains("#![no_std]"));
        assert!(main_rs.contains("panic_handler"));
    }

    #[test]
    fn test_scaffold_writes_every_file_of_the_catalog() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        for template in project_templates() {
            let desc = ProjectDescriptor {
                name: format!("{}_project", template.id),
                parent_dir: root.to_string_lossy().to_string(),
                project_type: template.project_type,
                edition: RustEdition::E2021,
                author: None,
                initialize_git: false,
                custom_template_id: Some(template.id.clone()),
            };

            let info = create_project(&desc).unwrap();
            let project_path = Path::new(&info.path);

            for file in &template.files {
                assert!(
                    project_path.join(file).exists(),
                    "template '{}' should write '{}'",
                    template.id,
                    file
                );
            }
        }
    }

    #[test]
    fn test_template_dependencies_are_written_to_the_cargo_toml() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let cases = vec![
            ("cli_binary", "clap"),
            ("tokio_async", "tokio"),
            ("bevy_game", "bevy"),
        ];

        for (template_id, dependency) in cases {
            let desc = ProjectDescriptor {
                name: format!("{template_id}_project"),
                parent_dir: root.to_string_lossy().to_string(),
                project_type: ProjectType::Binary,
                edition: RustEdition::E2021,
                author: None,
                initialize_git: false,
                custom_template_id: Some(template_id.to_string()),
            };

            let info = create_project(&desc).unwrap();
            let cargo_toml = fs::read_to_string(Path::new(&info.path).join("Cargo.toml")).unwrap();
            assert!(
                cargo_toml.contains(dependency),
                "template '{template_id}' should depend on '{dependency}'"
            );
        }
    }

    #[test]
    fn test_unknown_template_id_keeps_the_default_project() {
        let (tmp, _store) = test_env();
        let root = tmp.path();

        let desc = ProjectDescriptor {
            name: "default_project".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: Some("not_a_template".to_string()),
        };

        let info = create_project(&desc).unwrap();
        let project_path = Path::new(&info.path);

        let main_rs = fs::read_to_string(project_path.join("src").join("main.rs")).unwrap();
        assert!(main_rs.contains("Hello, world from RustDroid!"));

        let cargo_toml = fs::read_to_string(project_path.join("Cargo.toml")).unwrap();
        assert!(!cargo_toml.contains("clap"));
    }

    #[test]
    fn test_create_project_rolls_back_directory_when_git_init_fails() {
        let (tmp, _store) = test_env();
        let root = tmp.path();
        let project_dir = root.join("rollback_test");

        let desc = ProjectDescriptor {
            name: "rollback_test".to_string(),
            parent_dir: root.to_string_lossy().to_string(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: true,
            custom_template_id: None,
        };

        let error = create_project_with_git_init(&project_dir, &desc, |_| {
            bail!("repository path is not owned by current user")
        })
        .expect_err("failing git init must fail project creation");

        let chain = format!("{error:#}");
        assert!(chain.contains("Failed to initialize the Git repository"));
        assert!(chain.contains("repository path is not owned by current user"));
        assert!(
            !project_dir.exists(),
            "incomplete project directory must be removed on failure"
        );
        assert!(
            list_projects(root).unwrap().is_empty(),
            "failed project must not appear after refreshing the list"
        );
    }
}
