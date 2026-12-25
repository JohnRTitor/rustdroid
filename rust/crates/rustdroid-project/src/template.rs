use {
    super::{
        cargo_toml,
        models::{ProjectDescriptor, ProjectTemplateInfo, ProjectType},
    },
    anyhow::{Context, Result},
    std::{fmt::Write as _, fs, path::Path},
};

/// The author of the builtin project templates.
const BUILTIN_AUTHOR: &str = "RustDroid";

/// The default library entry point, shared by the default project and the
/// `library` template.
const DEFAULT_LIBRARY_LIB_RS: &str = r"pub fn add(left: u64, right: u64) -> u64 {
    left + right
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_works() {
        let result = add(2, 2);
        assert_eq!(result, 4);
    }
}
";

/// A builtin project template of the Template Hub.
struct BuiltinTemplate {
    /// Stable identifier, used as `ProjectDescriptor::custom_template_id`.
    id: &'static str,
    /// Display name shown in the Template Hub.
    name: &'static str,
    /// Category the template is filed under.
    category: &'static str,
    /// One line description of the template.
    description: &'static str,
    /// Search tags of the template.
    tags: &'static [&'static str],
    /// Kind of project the template creates.
    project_type: ProjectType,
    /// Files the template writes, relative to the project root. Every project
    /// additionally receives a `.gitignore` and a `README.md`.
    files: &'static [&'static str],
    /// Dependencies added to the generated `Cargo.toml`.
    dependencies: &'static [(&'static str, &'static str)],
    /// Extra sections appended to the generated `Cargo.toml`.
    cargo_sections: &'static [(&'static str, &'static str)],
    /// Content of `src/main.rs`.
    main_rs: Option<&'static str>,
    /// Content of `src/lib.rs`.
    lib_rs: Option<&'static str>,
    /// Extra files written by the template, as (relative path, content).
    extra_files: &'static [(&'static str, &'static str)],
}

/// The builtin templates of the Template Hub, in display order.
const BUILTIN_TEMPLATES: &[BuiltinTemplate] = &[
    BuiltinTemplate {
        id: "cli_binary",
        name: "CLI Binary (clap)",
        category: "Console & Core",
        description: "Command line application with clap argument parsing, help output and errors.",
        tags: &["cli", "clap", "console", "binary"],
        project_type: ProjectType::Binary,
        files: &["Cargo.toml", "src/main.rs"],
        dependencies: &[("clap", "{ version = \"4\", features = [\"derive\"] }")],
        cargo_sections: &[],
        main_rs: Some(
            r#"use clap::Parser;

/// A RustDroid command line application.
#[derive(Parser, Debug)]
#[command(author, version, about, long_about = None)]
struct Args {
    /// Name of the person to greet.
    #[arg(short, long, default_value = "world")]
    name: String,

    /// How often the greeting is printed.
    #[arg(short, long, default_value_t = 1)]
    count: u8,
}

fn main() {
    let args = Args::parse();

    for _ in 0..args.count {
        println!("Hello, {}! Welcome to RustDroid.", args.name);
    }
}
"#,
        ),
        lib_rs: None,
        extra_files: &[],
    },
    BuiltinTemplate {
        id: "library",
        name: "Library (with tests)",
        category: "Architecture & OOP",
        description: "Reusable library crate with a public API and unit tests.",
        tags: &["library", "api", "tests", "architecture"],
        project_type: ProjectType::Library,
        files: &["Cargo.toml", "src/lib.rs"],
        dependencies: &[],
        cargo_sections: &[],
        main_rs: None,
        lib_rs: Some(DEFAULT_LIBRARY_LIB_RS),
        extra_files: &[],
    },
    BuiltinTemplate {
        id: "wasm32",
        name: "WebAssembly (wasm32-unknown-unknown)",
        category: "Build Systems",
        description: "WebAssembly library compiled to wasm32-unknown-unknown for the browser.",
        tags: &["wasm", "webassembly", "cdylib", "build-systems"],
        // The template writes a `src/lib.rs`: the project is a library, not a
        // binary, so that the catalog, the hub and the created project agree.
        project_type: ProjectType::Library,
        files: &["Cargo.toml", "src/lib.rs"],
        dependencies: &[],
        cargo_sections: &[("[lib]", "crate-type = [\"cdylib\"]")],
        main_rs: None,
        lib_rs: Some(
            r#"//! WebAssembly bindings, compiled to `wasm32-unknown-unknown`.
//!
//! Build the module with `cargo build --target wasm32-unknown-unknown` and
//! load the resulting `.wasm` file from JavaScript.

/// Adds two numbers and returns the result.
pub fn add(left: u32, right: u32) -> u32 {
    left + right
}

/// Returns the greeting for the given name.
pub fn greet(name: &str) -> String {
    format!("Hello, {}! Welcome to RustDroid.", name)
}
"#,
        ),
        extra_files: &[],
    },
    BuiltinTemplate {
        id: "tokio_async",
        name: "Async Service (Tokio)",
        category: "Architecture & OOP",
        description: "Asynchronous service skeleton running on the Tokio multi threaded runtime.",
        tags: &["async", "tokio", "runtime", "service"],
        project_type: ProjectType::Binary,
        files: &["Cargo.toml", "src/main.rs"],
        dependencies: &[(
            "tokio",
            "{ version = \"1\", features = [\"macros\", \"rt-multi-thread\", \"time\"] }",
        )],
        cargo_sections: &[],
        main_rs: Some(
            r#"use std::time::Duration;

/// A minimal asynchronous service built on the Tokio runtime.
#[tokio::main]
async fn main() {
    let service = Service::new("RustDroid");

    match service.run().await {
        Ok(message) => println!("{}", message),
        Err(error) => eprintln!("Service failed: {}", error),
    }
}

/// A tiny asynchronous worker.
struct Service {
    name: String,
}

impl Service {
    fn new(name: &str) -> Self {
        Self {
            name: name.to_string(),
        }
    }

    /// Performs the asynchronous work of the service.
    async fn run(&self) -> Result<String, String> {
        tokio::time::sleep(Duration::from_millis(50)).await;
        Ok(format!("{} finished its asynchronous work", self.name))
    }
}
"#,
        ),
        lib_rs: None,
        extra_files: &[],
    },
    BuiltinTemplate {
        id: "bevy_game",
        name: "Game (Bevy)",
        category: "Build Systems",
        description: "Minimal Bevy game with a window, a camera and an animated sprite.",
        tags: &["gamedev", "bevy", "graphics", "game"],
        project_type: ProjectType::Binary,
        files: &["Cargo.toml", "src/main.rs"],
        dependencies: &[("bevy", "\"0.14\"")],
        cargo_sections: &[],
        main_rs: Some(
            r"use bevy::prelude::*;

fn main() {
    App::new()
        .add_plugins(DefaultPlugins)
        .add_systems(Startup, setup)
        .add_systems(Update, animate)
        .run();
}

/// Spawns the camera and the player sprite.
fn setup(mut commands: Commands) {
    commands.spawn(Camera2dBundle::default());
    commands.spawn((
        SpriteBundle {
            sprite: Sprite::from_color(Color::WHITE, Vec2::new(50.0, 50.0)),
            ..default()
        },
        Transform::from_xyz(0.0, 0.0, 0.0),
    ));
}

/// Moves the player sprite in a circle.
fn animate(time: Res<Time>) {
    let angle = time.elapsed_seconds();
    // Query the sprite and update its transform here.
    let _ = angle;
}
",
        ),
        lib_rs: None,
        extra_files: &[],
    },
    BuiltinTemplate {
        id: "no_std",
        name: "Embedded (no_std)",
        category: "Embedded & Systems",
        description: "Bare metal firmware skeleton without the standard library and with a panic handler.",
        tags: &["no-std", "embedded", "bare-metal", "firmware"],
        project_type: ProjectType::Binary,
        files: &["Cargo.toml", "src/main.rs", ".cargo/config.toml"],
        dependencies: &[],
        cargo_sections: &[
            ("[profile.dev]", "panic = \"abort\""),
            ("[profile.release]", "panic = \"abort\""),
        ],
        main_rs: Some(
            r#"//! Bare metal firmware skeleton, built without the standard library.
//!
//! The crate provides its own panic handler and entry point, the reset
//! vector of the board calls `_start`.

#![no_std]
#![no_main]

use core::panic::PanicInfo;

/// The panic handler required by `#![no_std]` binaries.
#[panic_handler]
fn panic(_info: &PanicInfo) -> ! {
    loop {}
}

/// The firmware entry point, called by the reset vector.
#[unsafe(export_name = "_start")]
pub extern "C" fn start() -> ! {
    // Initialise the peripherals of the board here.
    loop {}
}
"#,
        ),
        lib_rs: None,
        extra_files: &[(
            ".cargo/config.toml",
            r#"# RustDroid embedded template configuration.
# Uncomment and adjust the target triple of your board.
[build]
# target = "thumbv7em-none-eabihf"
"#,
        )],
    },
];

/// Legacy identifiers that are mapped onto a builtin template.
const TEMPLATE_ALIASES: &[(&str, &str)] = &[("cli_args", "cli_binary")];

/// The builtin project templates offered by the Template Hub.
#[must_use]
pub fn project_templates() -> Vec<ProjectTemplateInfo> {
    BUILTIN_TEMPLATES
        .iter()
        .map(|template| ProjectTemplateInfo {
            id: template.id.to_string(),
            name: template.name.to_string(),
            category: template.category.to_string(),
            description: template.description.to_string(),
            author: BUILTIN_AUTHOR.to_string(),
            tags: template
                .tags
                .iter()
                .map(std::string::ToString::to_string)
                .collect(),
            project_type: template.project_type,
            files: template
                .files
                .iter()
                .map(std::string::ToString::to_string)
                .collect(),
        })
        .collect()
}

/// Look up a builtin template by its identifier.
fn find_builtin_template(id: &str) -> Option<&'static BuiltinTemplate> {
    let id = id.trim();

    BUILTIN_TEMPLATES
        .iter()
        .find(|template| template.id == id)
        .or_else(|| {
            TEMPLATE_ALIASES
                .iter()
                .find(|(alias, _)| *alias == id)
                .and_then(|(_, target)| BUILTIN_TEMPLATES.iter().find(|t| t.id == *target))
        })
}

/// The template selected by the project descriptor, if any.
fn selected_template(desc: &ProjectDescriptor) -> Option<&'static BuiltinTemplate> {
    if desc.project_type == ProjectType::Workspace {
        // A workspace has no crate of its own, so no template is applied.
        return None;
    }

    desc.custom_template_id
        .as_deref()
        .and_then(find_builtin_template)
}

/// The content of the `Cargo.toml` of the project, including the dependencies
/// and the extra sections required by the selected template.
#[must_use]
pub fn cargo_toml_content(desc: &ProjectDescriptor) -> String {
    let Some(template) = selected_template(desc) else {
        return cargo_toml::generate_cargo_toml(desc);
    };

    let mut content = cargo_toml::generate_cargo_toml(desc);

    for (name, version) in template.dependencies {
        // Writing into a `String` cannot fail.
        let _ = writeln!(content, "{name} = {version}");
    }

    for (section, body) in template.cargo_sections {
        content.push('\n');
        content.push_str(section);
        content.push('\n');
        content.push_str(body);
        content.push('\n');
    }

    content
}

/// Write the files of the project: the `Cargo.toml` (including the
/// dependencies of the selected template), the `.gitignore`, the `README.md`
/// and the entry point of the template.
///
/// # Errors
///
/// Returns an error when the project files cannot be written.
pub fn scaffold_project_files(project_dir: &Path, desc: &ProjectDescriptor) -> Result<()> {
    let src_dir = project_dir.join("src");
    fs::create_dir_all(&src_dir)
        .with_context(|| format!("Failed to create src dir at {}", src_dir.display()))?;

    // Create Cargo.toml
    fs::write(project_dir.join("Cargo.toml"), cargo_toml_content(desc))
        .context("Failed to write Cargo.toml")?;

    // Create .gitignore
    let gitignore = r"# Generated by RustDroid
/target
**/*.rs.bk
Cargo.lock
.DS_Store
";
    let _ = fs::write(project_dir.join(".gitignore"), gitignore);

    // Create README.md
    let readme = match selected_template(desc) {
        Some(template) => format!(
            "# {name}\n\n{description}\n\nCreated with the RustDroid `{template}` template.\n\n## Build & Run\n\n```bash\ncargo run\n```\n",
            name = desc.name,
            description = template.description,
            template = template.id
        ),
        None => format!(
            "# {name}\n\nA Rust project created with RustDroid.\n\n## Build & Run\n\n```bash\ncargo run\n```\n",
            name = desc.name
        ),
    };
    let _ = fs::write(project_dir.join("README.md"), readme);

    match selected_template(desc) {
        Some(template) => scaffold_template(project_dir, template)?,
        None => scaffold_default(project_dir, desc)?,
    }

    Ok(())
}

/// Write the entry point and the extra files of a builtin template.
fn scaffold_template(project_dir: &Path, template: &BuiltinTemplate) -> Result<()> {
    if let Some(main_rs) = template.main_rs {
        fs::write(project_dir.join("src").join("main.rs"), main_rs)
            .context("Failed to write src/main.rs")?;
    }

    if let Some(lib_rs) = template.lib_rs {
        fs::write(project_dir.join("src").join("lib.rs"), lib_rs)
            .context("Failed to write src/lib.rs")?;
    }

    for (relative_path, content) in template.extra_files {
        let path = project_dir.join(relative_path);
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .with_context(|| format!("Failed to create directory {}", parent.display()))?;
        }
        fs::write(&path, content).with_context(|| format!("Failed to write {}", path.display()))?;
    }

    Ok(())
}

/// Write the default files of a project without a builtin template.
fn scaffold_default(project_dir: &Path, desc: &ProjectDescriptor) -> Result<()> {
    match desc.project_type {
        ProjectType::Binary => {
            let main_rs = r#"fn main() {
    println!("Hello, world from RustDroid!");
}
"#;
            fs::write(project_dir.join("src").join("main.rs"), main_rs)
                .context("Failed to write src/main.rs")?;
        }
        ProjectType::Library => {
            fs::write(
                project_dir.join("src").join("lib.rs"),
                DEFAULT_LIBRARY_LIB_RS,
            )
            .context("Failed to write src/lib.rs")?;
        }
        ProjectType::Workspace => {
            // Root workspace already has Cargo.toml, create a crates directory
            let crates_dir = project_dir.join("crates");
            let _ = fs::create_dir_all(&crates_dir);
        }
    }

    Ok(())
}
