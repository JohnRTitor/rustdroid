pub use rustdroid_project::models::{
    ProjectDescriptor, ProjectInfo, ProjectMetadata, ProjectTemplateInfo, ProjectType, RustEdition,
};
use std::path::Path;

#[flutter_rust_bridge::frb(mirror(ProjectType))]
pub enum _ProjectType {
    Binary,
    Library,
    Workspace,
}

#[flutter_rust_bridge::frb(mirror(RustEdition))]
pub enum _RustEdition {
    E2015,
    E2018,
    E2021,
    E2024,
}

#[flutter_rust_bridge::frb(mirror(ProjectMetadata))]
pub struct _ProjectMetadata {
    pub name: String,
    pub language: String,
    pub project_type: ProjectType,
    pub edition: RustEdition,
    pub created_at: String,
    pub last_edited_at: String,
    pub pin: Option<i32>,
    pub archived_at: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(ProjectInfo))]
pub struct _ProjectInfo {
    pub id: String,
    pub path: String,
    pub metadata: ProjectMetadata,
    pub target_binary: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(ProjectDescriptor))]
pub struct _ProjectDescriptor {
    pub name: String,
    pub parent_dir: String,
    pub project_type: ProjectType,
    pub edition: RustEdition,
    pub author: Option<String>,
    pub initialize_git: bool,
    pub custom_template_id: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(ProjectTemplateInfo))]
pub struct _ProjectTemplateInfo {
    pub id: String,
    pub name: String,
    pub category: String,
    pub description: String,
    pub author: String,
    pub tags: Vec<String>,
    pub project_type: ProjectType,
    pub files: Vec<String>,
}

/// Runs a blocking operation on the blocking pool of the runtime.
///
/// The heavy archive and file system work must not occupy a thread of the
/// bridge pool while it runs.
async fn run_blocking<T: Send + 'static>(
    work: impl FnOnce() -> Result<T, String> + Send + 'static,
) -> Result<T, String> {
    match tokio::task::spawn_blocking(work).await {
        Ok(result) => result,
        Err(error) => Err(format!("The background task failed: {error}")),
    }
}

/// # Errors
///
/// Returns an error when the project cannot be created.
pub fn create_project(
    name: String,
    parent_dir: String,
    project_type: ProjectType,
    edition: RustEdition,
    author: Option<String>,
    initialize_git: bool,
    custom_template_id: Option<String>,
) -> Result<ProjectInfo, String> {
    let desc = ProjectDescriptor {
        name,
        parent_dir,
        project_type,
        edition,
        author,
        initialize_git,
        custom_template_id,
    };
    rustdroid_project::create_project(&desc).map_err(|e| format!("{e:#}"))
}

/// # Errors
///
/// Returns an error when the projects cannot be listed.
pub fn list_projects(root_dir: String) -> Result<Vec<ProjectInfo>, String> {
    rustdroid_project::list_projects(Path::new(&root_dir)).map_err(|e| format!("{e:#}"))
}

/// Reads the metadata of one project.
///
/// # Errors
///
/// Returns an error when the project metadata cannot be read.
pub fn get_project_info(project_path: String) -> Result<ProjectInfo, String> {
    rustdroid_project::get_project_info(Path::new(&project_path)).map_err(|e| format!("{e:#}"))
}

/// # Errors
///
/// Returns an error when the folder cannot be imported.
pub async fn import_project_folder(
    source_dir: String,
    target_root: String,
) -> Result<ProjectInfo, String> {
    run_blocking(move || {
        rustdroid_project::import_project_folder(Path::new(&source_dir), Path::new(&target_root))
            .map_err(|e| format!("{e:#}"))
    })
    .await
}

/// # Errors
///
/// Returns an error when the archive cannot be imported.
pub async fn import_project_zip(
    zip_bytes: Vec<u8>,
    target_root: String,
    project_name: Option<String>,
) -> Result<ProjectInfo, String> {
    run_blocking(move || {
        rustdroid_project::import_project_zip(
            &zip_bytes,
            Path::new(&target_root),
            project_name.as_deref(),
        )
        .map_err(|e| format!("{e:#}"))
    })
    .await
}

/// Import a project from a ZIP archive that is already on disk.
///
/// The archive is streamed from the file system, so that it never has to be
/// copied into the memory of the app.
///
/// # Errors
///
/// Returns an error when the archive cannot be read or imported.
pub async fn import_project_zip_from_path(
    zip_path: String,
    project_name: Option<String>,
    target_root: String,
) -> Result<ProjectInfo, String> {
    run_blocking(move || {
        rustdroid_project::import_project_zip_from_path(
            Path::new(&zip_path),
            Path::new(&target_root),
            project_name.as_deref(),
        )
        .map_err(|e| format!("{e:#}"))
    })
    .await
}

/// # Errors
///
/// Returns an error when the project cannot be compressed.
pub async fn export_project_zip(project_path: String) -> Result<Vec<u8>, String> {
    run_blocking(move || {
        rustdroid_project::export_project_zip(Path::new(&project_path)).map_err(|e| format!("{e:#}"))
    })
    .await
}

/// # Errors
///
/// Returns an error when the pin state cannot be saved.
pub fn set_project_pinned(project_path: String, is_pinned: bool) -> Result<ProjectInfo, String> {
    rustdroid_project::set_project_pinned(Path::new(&project_path), is_pinned)
        .map_err(|e| format!("{e:#}"))
}

/// # Errors
///
/// Returns an error when the archive state cannot be saved.
pub fn set_project_archived(
    project_path: String,
    is_archived: bool,
) -> Result<ProjectInfo, String> {
    rustdroid_project::set_project_archived(Path::new(&project_path), is_archived)
        .map_err(|e| format!("{e:#}"))
}

/// # Errors
///
/// Returns an error when the project cannot be deleted.
pub async fn delete_project(project_path: String) -> Result<(), String> {
    run_blocking(move || {
        rustdroid_project::delete_project(Path::new(&project_path)).map_err(|e| format!("{e:#}"))
    })
    .await
}

/// The builtin project templates offered by the Template Hub.
#[must_use]
pub fn list_project_templates() -> Vec<ProjectTemplateInfo> {
    rustdroid_project::project_templates()
}
