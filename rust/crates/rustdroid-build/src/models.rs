use serde::{Deserialize, Serialize};

use rustdroid_runtime::text::TextRange;

/// Cargo command action requested by user.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum BuildCommand {
    Check,
    Build,
    Run,
    Test,
    Clean,
}

impl BuildCommand {
    #[must_use]
    pub fn as_cargo_arg(&self) -> &'static str {
        match self {
            BuildCommand::Check => "check",
            BuildCommand::Build => "build",
            BuildCommand::Run => "run",
            BuildCommand::Test => "test",
            BuildCommand::Clean => "clean",
        }
    }
}

/// Cargo compilation profile.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BuildProfile {
    Debug,
    Release,
}

impl BuildProfile {
    /// The Cargo CLI flag for this profile, or `None` for the default debug profile.
    #[must_use]
    pub const fn as_cargo_arg(self) -> Option<&'static str> {
        match self {
            Self::Debug => None,
            Self::Release => Some("--release"),
        }
    }
}

/// The level of a compiler diagnostic, with the spelling rustc prints.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum CompilerLevel {
    Error,
    Warning,
    Note,
    Help,
    FailureNote,
    Ice,
}

impl CompilerLevel {
    /// The name of the level, with the spelling rustc prints.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Error => "error",
            Self::Warning => "warning",
            Self::Note => "note",
            Self::Help => "help",
            Self::FailureNote => "failure-note",
            Self::Ice => "error: internal compiler error",
        }
    }
}

/// Structured compiler message parsed from `cargo --message-format=json`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CompilerMessage {
    pub level: CompilerLevel,
    pub message: String,
    pub file_path: Option<String>,
    pub range: TextRange,
    pub rendered: Option<String>,
}

/// High-level phase parsed from Cargo's live output.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum BuildPhase {
    Checking,
    ResolvingDependencies,
    Downloading,
    Compiling,
    Linking,
    Running,
    TestsPassed,
    Succeeded,
    Failed,
    Cancelled,
}

/// The outcome of a finished Cargo invocation.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct BuildOutcome {
    pub success: bool,
    pub exit_code: i32,
    pub duration_ms: u64,
}

/// Final outcome of a Cargo build or check execution.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BuildResult {
    pub outcome: BuildOutcome,
    pub messages: Vec<CompilerMessage>,
    pub raw_output: String,
}

#[cfg(test)]
mod tests {
    use super::BuildProfile;

    #[test]
    fn test_build_profile_cargo_arg() {
        assert_eq!(BuildProfile::Debug.as_cargo_arg(), None);
        assert_eq!(BuildProfile::Release.as_cargo_arg(), Some("--release"));
    }
}
