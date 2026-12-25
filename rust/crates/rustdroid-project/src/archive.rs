use {
    anyhow::{Context, Result, bail},
    std::{
        fs::{self, File},
        io::{Cursor, Read, Seek, Write},
        path::{Component, Path, PathBuf},
    },
    zip::{ZipArchive, ZipWriter, write::SimpleFileOptions},
};

/// The name of the folder an archive is imported into when its name cannot
/// be derived from the archive itself.
const DEFAULT_IMPORT_NAME: &str = "imported_project";

/// The maximum number of entries of an imported archive.
const MAX_ARCHIVE_ENTRIES: usize = 100_000;

/// The maximum uncompressed size of one entry of an imported archive
/// (256 MiB).
const MAX_ENTRY_SIZE: u64 = 256 * 1024 * 1024;

/// The maximum uncompressed size of a whole imported archive (1 GiB).
///
/// The compressed size is bounded by the SAF import budget; the uncompressed
/// size is not, so a crafted archive could otherwise fill the storage.
const MAX_TOTAL_SIZE: u64 = 1024 * 1024 * 1024;

/// The buffer of the extraction copy.
const COPY_BUFFER_SIZE: usize = 64 * 1024;

/// # Errors
///
/// Returns an error when the project does not exist or the archive cannot be written.
pub fn export_project_zip(project_dir: &Path) -> Result<Vec<u8>> {
    if !project_dir.exists() {
        bail!("Project path does not exist: {}", project_dir.display());
    }

    let mut buffer = Vec::new();
    {
        let mut zip = ZipWriter::new(Cursor::new(&mut buffer));
        let options = SimpleFileOptions::default()
            .compression_method(zip::CompressionMethod::Deflated)
            .unix_permissions(0o755);

        let walker = ignore::WalkBuilder::new(project_dir)
            // The export carries the hidden files of the project
            // (`.rustdroid/`, `.github/`, `.gitignore`): only the ignored and
            // the heavy directories are skipped.
            .hidden(false)
            // The project may not be a git repository yet, its `.gitignore`
            // rules are honoured anyway.
            .require_git(false)
            // Only the ignore files of the project apply, not the ones of a
            // repository that happens to contain it - and not the global
            // excludes of the machine that exports the project.
            .parents(false)
            .git_global(false)
            .git_exclude(false)
            .filter_entry(|entry| {
                let name = entry.path().file_name().unwrap_or_default();
                // Exclude target build artifacts and git internals
                name != "target" && name != ".git"
            })
            .build();

        for entry in walker.flatten() {
            let path = entry.path();
            let relative = path
                .strip_prefix(project_dir)
                .context("Failed to compute relative path")?;

            let relative_str = relative.to_string_lossy();
            if relative_str.is_empty() {
                continue;
            }

            match entry.file_type() {
                Some(kind) if kind.is_file() => {
                    zip.start_file(relative_str, options)?;
                    // The file is streamed into the archive: a large project file
                    // is never held in memory as a whole.
                    let mut file = File::open(path)?;
                    std::io::copy(&mut file, &mut zip)?;
                }
                Some(kind) if kind.is_dir() => {
                    zip.add_directory(relative_str, options)?;
                }
                _ => {}
            }
        }
        zip.finish()?;
    }

    Ok(buffer)
}

/// Import a project from an archive that is already in memory.
///
/// # Errors
///
/// Returns an error when the archive is invalid or the project cannot be extracted.
pub fn import_project_zip(
    zip_bytes: &[u8],
    destination_root: &Path,
    project_name: Option<&str>,
) -> Result<PathBuf> {
    let archive = ZipArchive::new(Cursor::new(zip_bytes)).context("Invalid ZIP archive payload")?;

    import_archive(archive, destination_root, project_name)
}

/// Import a project from an archive that is already on the disk.
///
/// The archive is read from the file instead of being copied into the memory
/// of the app: a large archive never has to be held in the memory twice.
///
/// # Errors
///
/// Returns an error when the archive cannot be opened, is invalid or the project cannot be extracted.
pub fn import_project_zip_from_path(
    zip_path: &Path,
    destination_root: &Path,
    project_name: Option<&str>,
) -> Result<PathBuf> {
    let file = File::open(zip_path)
        .with_context(|| format!("Failed to open the ZIP archive: {}", zip_path.display()))?;
    let archive = ZipArchive::new(file).context("Invalid ZIP archive payload")?;

    import_archive(archive, destination_root, project_name)
}

/// The shared logic of the ZIP import.
///
/// The archive is read from `archive`, the project is extracted into a new
/// folder of `destination_root` and the path of that folder is returned.
fn import_archive<R: Read + Seek>(
    mut archive: ZipArchive<R>,
    destination_root: &Path,
    project_name: Option<&str>,
) -> Result<PathBuf> {
    // Check if zip contains a single root directory or flat files
    let has_single_root = {
        let mut has_root = true;
        for i in 0..archive.len() {
            let file = archive.by_index(i)?;
            let Some(relative) = file.enclosed_name() else {
                continue;
            };
            if relative.components().count() == 1
                && !file.is_dir()
                && relative == Path::new("Cargo.toml")
            {
                has_root = false;
                break;
            }
        }
        has_root
    };

    // Determine project target folder name
    let name = match project_name {
        Some(requested) => {
            let Some(name) = safe_folder_name(requested) else {
                bail!("Invalid project name '{requested}': it must be a single folder name");
            };
            name
        }
        // A flat archive holds the files of the project itself: it has no
        // folder that could name the project.
        None if !has_single_root => DEFAULT_IMPORT_NAME.to_string(),
        None => derive_project_name(&mut archive),
    };

    let target_dir = destination_root.join(&name);
    if target_dir.exists() {
        bail!("A project named '{name}' already exists in the target directory");
    }

    if archive.len() > MAX_ARCHIVE_ENTRIES {
        bail!(
            "Refusing to import an archive with {} entries: the limit is {}",
            archive.len(),
            MAX_ARCHIVE_ENTRIES
        );
    }

    fs::create_dir_all(&target_dir)
        .with_context(|| format!("Failed to create project dir: {}", target_dir.display()))?;

    let result = extract_archive_entries(&mut archive, &target_dir, has_single_root);
    if result.is_err() {
        // Remove the partial directory on failure so broken imports leave no debris.
        let _ = fs::remove_dir_all(&target_dir);
    }
    result?;

    Ok(target_dir)
}

fn extract_archive_entries<R: Read + Seek>(
    archive: &mut ZipArchive<R>,
    target_dir: &Path,
    has_single_root: bool,
) -> Result<()> {
    let mut total_size = 0u64;
    // The copy buffer is reused for every entry of the archive.
    let mut buffer = vec![0u8; COPY_BUFFER_SIZE];
    for i in 0..archive.len() {
        let mut file = archive.by_index(i)?;

        // The entry has to stay inside the target directory: an absolute or a
        // relative path would write outside of it.
        let Some(relative) = file.enclosed_name() else {
            continue;
        };

        let outpath = if has_single_root {
            // Strip the first component if all files are wrapped in a root dir
            let mut components = relative.components();
            components.next();
            let sub_path = components.as_path();
            if sub_path.as_os_str().is_empty() {
                continue;
            }
            target_dir.join(sub_path)
        } else {
            target_dir.join(&relative)
        };

        if file.is_dir() {
            fs::create_dir_all(&outpath)?;
        } else {
            if file.size() > MAX_ENTRY_SIZE {
                bail!(
                    "Refusing to import the entry '{}': it declares {} bytes, the limit is {}",
                    outpath.display(),
                    file.size(),
                    MAX_ENTRY_SIZE
                );
            }
            if let Some(p) = outpath.parent()
                && !p.exists()
            {
                fs::create_dir_all(p)?;
            }
            let mut outfile = File::create(&outpath)?;
            // The declared size can lie: the bytes that are actually written
            // are counted against the total limit.
            loop {
                let read = file.read(&mut buffer)?;
                if read == 0 {
                    break;
                }
                total_size += read as u64;
                if total_size > MAX_TOTAL_SIZE {
                    drop(outfile);
                    let _ = fs::remove_file(&outpath);
                    bail!(
                        "Refusing to import the archive: it expands beyond the maximum size of {MAX_TOTAL_SIZE} bytes"
                    );
                }
                outfile.write_all(&buffer[..read])?;
            }
        }
    }

    Ok(())
}

/// The name of the folder the archive is imported into.
///
/// The name is the first folder of the archive: an entry with an absolute or
/// a relative path never contributes a name that could point outside of the
/// destination directory.
fn derive_project_name<R: Read + Seek>(archive: &mut ZipArchive<R>) -> String {
    for i in 0..archive.len() {
        let Ok(file) = archive.by_index(i) else {
            continue;
        };
        let Some(relative) = file.enclosed_name() else {
            continue;
        };

        let mut components = relative.components();
        let Some(first) = components.next() else {
            continue;
        };
        if !matches!(first, Component::Normal(_)) {
            continue;
        }
        // A file at the root of the archive does not name the project.
        if components.next().is_none() && !file.is_dir() {
            continue;
        }

        let Some(name) = first.as_os_str().to_str() else {
            continue;
        };
        let Some(name) = safe_folder_name(name) else {
            continue;
        };
        if name == "Cargo.toml" || name.starts_with('.') {
            continue;
        }

        return name;
    }

    DEFAULT_IMPORT_NAME.to_string()
}

/// A folder name that cannot escape the directory it is joined to.
///
/// The name has to be a single normal path component: an empty name, `.`,
/// `..`, an absolute path and a name with a separator are all refused.
fn safe_folder_name(name: &str) -> Option<String> {
    let name = name.trim();
    if name.is_empty() || name.contains('\\') {
        return None;
    }

    let path = Path::new(name);
    let mut components = path.components();
    let first = components.next()?;
    if components.next().is_some() {
        // The name holds more than one path component.
        return None;
    }
    if !matches!(first, Component::Normal(_)) {
        return None;
    }

    let name = first.as_os_str().to_str()?.to_string();
    if name == "." || name == ".." {
        return None;
    }

    Some(name)
}

#[cfg(test)]
mod tests {
    use {super::*, tempfile::tempdir};

    /// Build an archive with the given entries.
    fn archive_with(entries: &[(&str, &str)]) -> Vec<u8> {
        let mut buffer = Vec::new();
        {
            let mut zip = ZipWriter::new(Cursor::new(&mut buffer));
            let options = SimpleFileOptions::default();
            for (name, content) in entries {
                zip.start_file(*name, options)
                    .expect("the entry should be added");
                zip.write_all(content.as_bytes())
                    .expect("the entry should be written");
            }
            zip.finish().expect("the archive should be finished");
        }
        buffer
    }

    /// The directory the archives are imported into.
    fn destination_root() -> tempfile::TempDir {
        let tmp = tempdir().expect("a temporary directory");
        fs::create_dir_all(tmp.path().join("projects")).expect("the root should be created");
        tmp
    }

    #[test]
    fn test_import_zip_derives_the_name_of_the_root_folder() {
        let root = destination_root();
        let buffer = archive_with(&[("my_project/Cargo.toml", "[package]\n")]);

        let target = import_project_zip(&buffer, &root.path().join("projects"), None)
            .expect("the archive should be imported");

        assert_eq!(target.file_name().unwrap(), "my_project");
        assert!(target.starts_with(root.path().join("projects")));
    }

    #[test]
    fn test_import_zip_names_a_flat_archive_after_the_fallback() {
        let root = destination_root();
        // A flat archive holds the files of the project itself: it has no
        // folder that could name the project.
        let buffer = archive_with(&[
            ("Cargo.toml", "[package]\n"),
            ("src/main.rs", "fn main() {}\n"),
        ]);

        let destination = root.path().join("projects");
        let target = import_project_zip(&buffer, &destination, None)
            .expect("the archive should be imported");

        assert_eq!(target.file_name().unwrap(), DEFAULT_IMPORT_NAME);
        assert!(target.join("Cargo.toml").exists());
        assert!(target.join("src").join("main.rs").exists());
    }

    #[test]
    fn test_import_zip_ignores_an_absolute_entry_name() {
        let root = destination_root();
        let buffer = archive_with(&[("/x", "boom"), ("Cargo.toml", "[package]\n")]);

        let destination = root.path().join("projects");
        let target = import_project_zip(&buffer, &destination, None)
            .expect("the archive should be imported");

        // The entry `/x` must not turn the target into the root directory.
        assert_eq!(target.file_name().unwrap(), DEFAULT_IMPORT_NAME);
        assert!(target.starts_with(&destination));
        assert_eq!(target.parent().unwrap(), destination.as_path());
    }

    #[test]
    fn test_import_zip_ignores_a_parent_entry_name() {
        let root = destination_root();
        let buffer = archive_with(&[("../evil", "boom"), ("Cargo.toml", "[package]\n")]);

        let destination = root.path().join("projects");
        let target = import_project_zip(&buffer, &destination, None)
            .expect("the archive should be imported");

        assert_eq!(target.file_name().unwrap(), DEFAULT_IMPORT_NAME);
        assert!(target.starts_with(&destination));
        // Nothing was written next to the destination directory.
        assert!(!root.path().join("evil").exists());
    }

    #[test]
    fn test_safe_folder_name_accepts_exactly_one_folder_name() {
        for accepted in ["project", "my_project", "RustDroid 2024"] {
            assert_eq!(
                safe_folder_name(accepted),
                Some(accepted.to_string()),
                "{accepted}"
            );
        }
        // The surrounding blanks are trimmed.
        assert_eq!(safe_folder_name("  project  "), Some("project".to_string()));

        for refused in ["", "   ", ".", "..", "a/b", "/absolute", "a\\b"] {
            assert_eq!(safe_folder_name(refused), None, "{refused}");
        }
    }

    #[test]
    fn test_import_zip_refuses_to_overwrite_existing_project() {
        let root = destination_root();
        let destination = root.path().join("projects");
        let existing = destination.join("my_project");
        fs::create_dir_all(&existing).expect("existing dir");
        fs::write(existing.join("keep.txt"), "original").expect("sentinel file");

        let buffer = archive_with(&[("my_project/Cargo.toml", "[package]\n")]);
        let error = import_project_zip(&buffer, &destination, None)
            .expect_err("must refuse overwriting existing project");
        assert!(error.to_string().contains("already exists"));
        assert_eq!(
            fs::read_to_string(existing.join("keep.txt")).unwrap(),
            "original"
        );
    }

    #[test]
    fn test_import_zip_refuses_a_project_name_with_a_separator() {
        let root = destination_root();
        let buffer = archive_with(&[("my_project/Cargo.toml", "[package]\n")]);

        let error = import_project_zip(&buffer, &root.path().join("projects"), Some("../evil"))
            .expect_err("an unsafe project name should be refused");
        assert!(error.to_string().contains("Invalid project name"));
        assert!(!root.path().join("evil").exists());
    }

    #[test]
    fn test_import_zip_from_path_reads_the_archive_from_the_disk() {
        let root = destination_root();
        let buffer = archive_with(&[("my_project/Cargo.toml", "[package]\n")]);

        let archive_path = root.path().join("archive.zip");
        fs::write(&archive_path, &buffer).expect("the archive should be written");

        let target = import_project_zip_from_path(
            &archive_path,
            &root.path().join("projects"),
            Some("from_path"),
        )
        .expect("the archive should be imported");

        assert_eq!(target.file_name().unwrap(), "from_path");
        assert!(target.join("Cargo.toml").exists());
    }

    #[test]
    fn test_import_zip_from_path_reports_a_missing_archive() {
        let root = destination_root();

        let error = import_project_zip_from_path(
            &root.path().join("missing.zip"),
            &root.path().join("projects"),
            None,
        )
        .expect_err("a missing archive should be reported");
        assert!(error.to_string().contains("Failed to open the ZIP archive"));
    }

    #[test]
    #[cfg(unix)]
    fn test_export_does_not_follow_a_symlink_out_of_the_project() {
        let dir = tempdir().expect("a temporary directory");
        let project = dir.path().join("project");
        fs::create_dir_all(&project).expect("the project directory");
        fs::write(project.join("main.rs"), "fn main() {}\n").expect("a project file");
        let secret = dir.path().join("secret.txt");
        fs::write(&secret, "secret\n").expect("a file outside the project");
        std::os::unix::fs::symlink(&secret, project.join("link.txt")).expect("the symlink");

        let bytes = export_project_zip(&project).expect("the archive is written");

        let mut archive = ZipArchive::new(Cursor::new(bytes)).expect("the archive is read");
        // The symlink is not followed: the file outside the project is never
        // exported.
        assert!(archive.by_name("link.txt").is_err());
        assert!(archive.by_name("main.rs").is_ok());
    }
}
