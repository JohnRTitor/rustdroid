//! Detection of the build targets of a Cargo manifest.
//!
//! The manifest is parsed with `cargo_toml`, so the workspace inheritance,
//! the auto-discovered targets (`src/bin/*.rs`, `examples/*.rs`, …) and the
//! crate types are exactly what Cargo itself would see.

use std::path::Path;

use {
    cargo_toml::Manifest,
    rustdroid_project::models::RustEdition,
    serde::{Deserialize, Serialize},
    thiserror::Error,
};

/// The kind of a Cargo build target.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CargoTargetKind {
    /// A binary.
    Bin,
    /// An example.
    Example,
    /// The library.
    Lib,
    /// An integration test.
    Test,
    /// A benchmark.
    Bench,
}

impl CargoTargetKind {
    /// The name of the kind as it is shown to the user.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            CargoTargetKind::Bin => "bin",
            CargoTargetKind::Example => "example",
            CargoTargetKind::Lib => "lib",
            CargoTargetKind::Test => "test",
            CargoTargetKind::Bench => "bench",
        }
    }
}

/// A build target of a Cargo package.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CargoTarget {
    /// The name of the target.
    pub name: String,
    /// The kind of the target.
    pub kind: CargoTargetKind,
    /// The source file of the target, relative to the manifest directory when
    /// Cargo declares it relatively.
    pub src_path: String,
    /// The features the target requires to be built.
    pub required_features: Vec<String>,
    /// Whether the target is a `cdylib` (a native game library).
    pub is_cdylib: bool,
}

/// A Cargo project that was inspected.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CargoProject {
    /// The name of the package.
    pub package_name: String,
    /// The version of the package.
    pub version: String,
    /// The edition of the package.
    pub edition: RustEdition,
    /// The directory of the manifest.
    pub manifest_dir: String,
    /// Whether the manifest is a workspace root.
    pub is_workspace: bool,
    /// The targets of the package.
    pub targets: Vec<CargoTarget>,
    /// Whether the package builds a native game library (`cdylib`).
    pub is_native_game: bool,
}

/// Errors of the Cargo manifest inspection.
#[derive(Debug, Error)]
pub enum CargoInspectError {
    /// The manifest does not exist.
    #[error("The manifest {path} does not exist")]
    NotFound {
        /// The requested path.
        path: String,
    },
    /// The manifest could not be read or parsed.
    #[error("The manifest {path} could not be read: {message}")]
    Read {
        /// The requested path.
        path: String,
        /// The reason of the failure.
        message: String,
    },
}

/// Inspects the Cargo project whose manifest is at `path`.
///
/// # Errors
///
/// Returns an error when the manifest does not exist or cannot be parsed.
pub fn inspect_manifest(path: &Path) -> Result<CargoProject, CargoInspectError> {
    if !path.is_file() {
        return Err(CargoInspectError::NotFound {
            path: path.display().to_string(),
        });
    }

    let manifest = Manifest::from_path(path).map_err(|error| CargoInspectError::Read {
        path: path.display().to_string(),
        message: error.to_string(),
    })?;

    let manifest_dir = path.parent().unwrap_or(Path::new("."));
    let package = manifest.package.as_ref();

    let mut targets = Vec::new();
    if let Some(lib) = &manifest.lib {
        let name = lib
            .name
            .clone()
            .or_else(|| package.map(|package| package.name.replace('-', "_")))
            .unwrap_or_else(|| "lib".to_string());
        targets.push(CargoTarget {
            name,
            kind: CargoTargetKind::Lib,
            src_path: lib.path.clone().unwrap_or_else(|| "src/lib.rs".to_string()),
            required_features: lib.required_features.clone(),
            is_cdylib: lib.crate_type.iter().any(|kind| kind == "cdylib"),
        });
    }
    for (kind, products) in [
        (CargoTargetKind::Bin, &manifest.bin),
        (CargoTargetKind::Example, &manifest.example),
        (CargoTargetKind::Test, &manifest.test),
        (CargoTargetKind::Bench, &manifest.bench),
    ] {
        for product in products {
            let Some(name) = product.name.clone() else {
                continue;
            };
            targets.push(CargoTarget {
                name,
                kind,
                src_path: product.path.clone().unwrap_or_default(),
                required_features: product.required_features.clone(),
                is_cdylib: product.crate_type.iter().any(|kind| kind == "cdylib"),
            });
        }
    }

    let is_native_game = targets
        .iter()
        .any(|target| target.kind == CargoTargetKind::Lib && target.is_cdylib);

    Ok(CargoProject {
        package_name: package.map_or_default(|package| package.name.clone()),
        version: package.map_or_default(|package| package.version().to_string()),
        edition: package.map_or(RustEdition::E2015, |package| edition_of(package.edition())),
        manifest_dir: manifest_dir.display().to_string(),
        is_workspace: manifest.workspace.is_some(),
        targets,
        is_native_game,
    })
}

/// The edition of a manifest, falling back to Cargo's own spelling for a
/// newer edition than this build knows.
#[must_use]
fn edition_of(edition: cargo_toml::Edition) -> RustEdition {
    match edition {
        cargo_toml::Edition::E2015 => RustEdition::E2015,
        cargo_toml::Edition::E2018 => RustEdition::E2018,
        cargo_toml::Edition::E2021 => RustEdition::E2021,
        cargo_toml::Edition::E2024 => RustEdition::E2024,
        // A newer edition than this build knows: fall back to the default.
        _ => RustEdition::default(),
    }
}

#[cfg(test)]
mod tests {
    use {super::*, std::fs, tempfile::TempDir};

    fn write_manifest(content: &str, files: &[&str]) -> (TempDir, std::path::PathBuf) {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let manifest = dir.path().join("Cargo.toml");
        fs::write(&manifest, content).expect("the manifest is written");
        for file in files {
            let path = dir.path().join(file);
            if let Some(parent) = path.parent() {
                fs::create_dir_all(parent).expect("the directory is created");
            }
            fs::write(path, "fn main() {}\n").expect("the source is written");
        }
        (dir, manifest)
    }

    #[test]
    fn test_detects_a_binary_package() {
        let (_dir, manifest) = write_manifest(
            r#"
[package]
name = "my-app"
version = "0.2.0"
edition = "2021"
"#,
            &["src/main.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        assert_eq!(project.package_name, "my-app");
        assert_eq!(project.version, "0.2.0");
        assert_eq!(project.edition, RustEdition::E2021);
        assert!(!project.is_workspace);
        assert!(!project.is_native_game);
        let bin = project
            .targets
            .iter()
            .find(|target| target.kind == CargoTargetKind::Bin)
            .expect("the binary is detected");
        assert_eq!(bin.name, "my-app");
        assert!(bin.src_path.ends_with("src/main.rs"));
    }

    #[test]
    fn test_detects_an_auto_discovered_binary() {
        let (_dir, manifest) = write_manifest(
            r#"
[package]
name = "multi"
version = "0.1.0"
edition = "2021"
"#,
            &["src/main.rs", "src/bin/worker.rs", "examples/demo.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        let bins: Vec<&str> = project
            .targets
            .iter()
            .filter(|target| target.kind == CargoTargetKind::Bin)
            .map(|target| target.name.as_str())
            .collect();
        assert!(bins.contains(&"multi"));
        assert!(bins.contains(&"worker"));
        assert!(
            project
                .targets
                .iter()
                .any(|target| target.kind == CargoTargetKind::Example && target.name == "demo")
        );
    }

    #[test]
    fn test_detects_a_cdylib_game() {
        let (_dir, manifest) = write_manifest(
            r#"
[package]
name = "my-game"
version = "0.1.0"
edition = "2021"

[lib]
name = "my_game"
crate-type = ["cdylib", "rlib"]
"#,
            &["src/lib.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        assert!(project.is_native_game);
        let lib = project
            .targets
            .iter()
            .find(|target| target.kind == CargoTargetKind::Lib)
            .expect("the library is detected");
        assert_eq!(lib.name, "my_game");
        assert!(lib.is_cdylib);
    }

    #[test]
    fn test_carries_the_required_features() {
        let (_dir, manifest) = write_manifest(
            r#"
[package]
name = "guarded"
version = "0.1.0"
edition = "2021"

[[bin]]
name = "guarded"
path = "src/main.rs"
required-features = ["gpu"]

[features]
gpu = []
"#,
            &["src/main.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        let bin = project
            .targets
            .iter()
            .find(|target| target.kind == CargoTargetKind::Bin)
            .expect("the binary is detected");
        assert_eq!(bin.required_features, vec!["gpu".to_string()]);
    }

    #[test]
    fn test_detects_a_workspace_root() {
        let (_dir, manifest) = write_manifest(
            r#"
[workspace]
members = []

[package]
name = "root"
version = "0.1.0"
edition = "2021"
"#,
            &["src/main.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        assert!(project.is_workspace);
    }

    #[test]
    fn test_detects_an_auto_discovered_library() {
        let (_dir, manifest) = write_manifest(
            r#"
[package]
name = "auto-lib"
version = "0.1.0"
edition = "2021"
"#,
            &["src/lib.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        let lib = project
            .targets
            .iter()
            .find(|target| target.kind == CargoTargetKind::Lib)
            .expect("the library is detected");
        assert_eq!(lib.name, "auto_lib");
        assert!(!lib.is_cdylib);
        assert!(!project.is_native_game);
    }

    #[test]
    fn test_detects_auto_discovered_tests_and_benches() {
        let (_dir, manifest) = write_manifest(
            r#"
[package]
name = "checked"
version = "0.1.0"
edition = "2021"
"#,
            &["src/lib.rs", "tests/integration.rs", "benches/speed.rs"],
        );

        let project = inspect_manifest(&manifest).expect("the project is inspected");

        assert!(
            project
                .targets
                .iter()
                .any(|target| target.kind == CargoTargetKind::Test && target.name == "integration")
        );
        assert!(
            project
                .targets
                .iter()
                .any(|target| target.kind == CargoTargetKind::Bench && target.name == "speed")
        );
    }

    #[test]
    fn test_missing_manifest_is_an_error() {
        let error = inspect_manifest(Path::new("/definitely/not/here/Cargo.toml"))
            .expect_err("a missing manifest is an error");

        assert!(matches!(error, CargoInspectError::NotFound { .. }));
    }

    #[test]
    fn test_malformed_manifest_is_an_error() {
        let (_dir, manifest) = write_manifest("this is not toml [", &[]);

        let error = inspect_manifest(&manifest).expect_err("a malformed manifest is an error");

        assert!(matches!(error, CargoInspectError::Read { .. }));
    }

    #[test]
    fn test_every_edition_is_mapped() {
        assert_eq!(edition_of(cargo_toml::Edition::E2015), RustEdition::E2015);
        assert_eq!(edition_of(cargo_toml::Edition::E2018), RustEdition::E2018);
        assert_eq!(edition_of(cargo_toml::Edition::E2021), RustEdition::E2021);
        assert_eq!(edition_of(cargo_toml::Edition::E2024), RustEdition::E2024);
    }
}
