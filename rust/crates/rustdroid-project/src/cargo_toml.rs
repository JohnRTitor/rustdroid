use {
    super::models::{ProjectDescriptor, ProjectType, RustEdition},
    anyhow::{Context, Result},
    std::{fs, path::Path},
};

pub struct ParsedCargoInfo {
    pub name: String,
    pub version: String,
    pub edition: RustEdition,
    pub is_lib: bool,
    pub is_bin: bool,
    pub is_workspace: bool,
}

#[must_use]
pub fn generate_cargo_toml(desc: &ProjectDescriptor) -> String {
    let edition_str = desc.edition.as_str();
    let author_line = desc
        .author
        .as_deref()
        .map(str::trim)
        .filter(|author| !author.is_empty())
        .map_or_default(authors_line);

    match desc.project_type {
        ProjectType::Binary | ProjectType::Library => format!(
            r#"[package]
name = {name}
version = "0.1.0"
edition = {edition}
{author_line}
[dependencies]
"#,
            name = toml_string(&desc.name),
            edition = toml_string(edition_str),
            author_line = author_line
        ),
        ProjectType::Workspace => r#"[workspace]
members = [
    # "crates/*"
]
resolver = "2"
"#
        .to_string(),
    }
}

/// A TOML string value.
///
/// The value is rendered by `toml_edit`, so a quote, a backslash or a newline
/// is escaped instead of ending the value and injecting another key.
fn toml_string(value: &str) -> String {
    toml_edit::Value::from(value).to_string()
}

/// The `authors = [...]` line of the manifest.
///
/// The line is rendered by `toml_edit`, so a quote, a backslash or a newline in
/// the author is escaped instead of injecting another TOML key.
fn authors_line(author: &str) -> String {
    let mut document = toml_edit::DocumentMut::new();
    let mut authors = toml_edit::Array::new();
    authors.push(author.trim());
    document["authors"] = toml_edit::value(authors);
    document.to_string()
}

/// # Errors
///
/// Returns an error when `Cargo.toml` is missing, unreadable or invalid.
pub fn parse_cargo_toml(project_dir: &Path) -> Result<ParsedCargoInfo> {
    let cargo_path = project_dir.join("Cargo.toml");
    let content = fs::read_to_string(&cargo_path)
        .with_context(|| format!("Failed to read Cargo.toml at {}", cargo_path.display()))?;

    // `from_path` resolves the workspace inheritance; a manifest of a
    // standalone workspace member has no root to inherit from, so the
    // incomplete parse is the fallback (the inherited values keep their
    // defaults).
    let manifest = cargo_toml::Manifest::from_path(&cargo_path)
        .or_else(|_| cargo_toml::Manifest::from_str(&content))
        .with_context(|| format!("Failed to parse Cargo.toml at {}", cargo_path.display()))?;

    let fallback_name = || {
        project_dir
            .file_name()
            .and_then(|name| name.to_str())
            .unwrap_or("unnamed")
            .to_string()
    };
    let package = manifest.package.as_ref();

    let name = package.map_or_else(fallback_name, |package| package.name.clone());

    let version = package
        .and_then(|package| package.version.get().ok())
        .map_or_else(|| "0.1.0".to_string(), ToString::to_string);

    // A manifest without an edition is a legacy project: Cargo compiles it
    // as Rust 2015, it is not the edition offered for new projects.
    let edition = package
        .and_then(|package| package.edition.get().ok().copied())
        .map_or(RustEdition::E2015, |edition| {
            RustEdition::from_str_loose(&edition.to_string())
        });

    // The manifest is completed by Cargo semantics: the auto-discovered
    // binaries and examples are part of it.
    let is_bin = project_dir.join("src").join("main.rs").exists() || !manifest.bin.is_empty();
    let is_lib = project_dir.join("src").join("lib.rs").exists() || manifest.lib.is_some();
    let is_workspace = manifest.workspace.is_some() && manifest.package.is_none();

    Ok(ParsedCargoInfo {
        name,
        version,
        edition,
        is_lib,
        is_bin,
        is_workspace,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_the_manifest_version_is_parsed() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"app\"\nversion = \"2.3.4-rc.1\"\nedition = \"2024\"\n",
        )
        .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("a valid manifest");

        assert_eq!(info.version, "2.3.4-rc.1");
    }

    #[test]
    fn test_the_manifest_edition_is_parsed() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"app\"\nversion = \"0.1.0\"\nedition = \"2024\"\n",
        )
        .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("a valid manifest");

        assert_eq!(info.edition, RustEdition::E2024);
    }

    #[test]
    fn test_a_manifest_without_an_edition_is_a_legacy_project() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"legacy\"\nversion = \"0.1.0\"\n",
        )
        .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("a valid manifest");

        assert_eq!(info.edition, RustEdition::E2015);
    }

    #[test]
    fn test_a_workspace_member_without_its_root_is_parsed_with_defaults() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"member\"\nversion.workspace = true\nedition.workspace = true\n",
        )
        .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("the incomplete manifest is still parsed");

        assert_eq!(info.name, "member");
        // The inherited values have no root to resolve against: the
        // documented defaults apply instead of failing the whole project.
        assert_eq!(info.version, "0.1.0");
        assert_eq!(info.edition, RustEdition::E2015);
    }

    #[test]
    fn test_an_explicit_library_section_marks_a_library() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"app\"\nversion = \"0.1.0\"\n\n[lib]\nname = \"app_lib\"\n",
        )
        .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("a valid manifest");

        assert!(info.is_lib);
        assert!(!info.is_bin);
    }

    #[test]
    fn test_an_explicit_binary_section_marks_a_binary() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"app\"\nversion = \"0.1.0\"\n\n[[bin]]\nname = \"app\"\npath = \"src/main.rs\"\n",
        )
        .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("a valid manifest");

        assert!(info.is_bin);
        assert!(!info.is_lib);
    }

    #[test]
    fn test_a_workspace_manifest_falls_back_to_the_directory_name() {
        let dir = tempfile::tempdir().expect("a temp dir");
        std::fs::write(dir.path().join("Cargo.toml"), "[workspace]\nmembers = []\n")
            .expect("the manifest");

        let info = parse_cargo_toml(dir.path()).expect("a valid manifest");

        assert_eq!(info.name, dir.path().file_name().unwrap().to_string_lossy());
        assert_eq!(info.version, "0.1.0");
        assert_eq!(info.edition, RustEdition::E2015);
        assert!(!info.is_lib);
        assert!(!info.is_bin);
    }

    #[test]
    fn test_the_author_is_escaped_and_cannot_inject_a_key() {
        let author = "Ada \"Lovelace\"\n[dependencies]\nevil = \"1\"";
        let desc = ProjectDescriptor {
            name: "app".to_string(),
            parent_dir: String::new(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: Some(author.to_string()),
            initialize_git: false,
            custom_template_id: None,
        };

        let content = generate_cargo_toml(&desc);
        let parsed: toml::Value =
            toml::from_str(&content).expect("the generated manifest is valid TOML");

        // The author is one literal value: no key was injected.
        assert_eq!(parsed["package"]["authors"][0].as_str(), Some(author));
        assert!(parsed["dependencies"].get("evil").is_none());
    }

    #[test]
    fn test_the_project_name_is_escaped_and_cannot_inject_a_key() {
        let name = "x\"\n[dependencies]\nevil = \"1\"";
        let desc = ProjectDescriptor {
            name: name.to_string(),
            parent_dir: String::new(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: None,
            initialize_git: false,
            custom_template_id: None,
        };

        let content = generate_cargo_toml(&desc);
        let parsed: toml::Value =
            toml::from_str(&content).expect("the generated manifest is valid TOML");

        assert_eq!(parsed["package"]["name"].as_str(), Some(name));
        assert!(parsed["dependencies"].get("evil").is_none());
    }

    #[test]
    fn test_an_empty_author_writes_no_authors_key() {
        let mut desc = ProjectDescriptor {
            name: "app".to_string(),
            parent_dir: String::new(),
            project_type: ProjectType::Binary,
            edition: RustEdition::E2021,
            author: Some("   ".to_string()),
            initialize_git: false,
            custom_template_id: None,
        };

        assert!(!generate_cargo_toml(&desc).contains("authors"));

        desc.author = None;
        assert!(!generate_cargo_toml(&desc).contains("authors"));
    }
}
