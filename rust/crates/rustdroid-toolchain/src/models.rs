use serde::{Deserialize, Serialize};

/// The status of one executable of the toolchain.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ToolInfo {
    /// Whether the executable was found.
    pub available: bool,
    /// The version line it reported, `None` when it is missing or broken.
    pub version: Option<String>,
}

/// Detailed status and version inventory of the on-device Rust toolchain.
///
/// Every tool is probed on its own: the toolchain directory first and the
/// system `PATH` as a fallback. A tool can therefore be available while
/// another one is missing (the language server is a separate component of
/// the toolchain release), and `available` is `true` even when a found
/// binary fails to report its version (`version` is `None` then).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ToolchainInfo {
    /// The directory the tools were looked up in.
    pub install_path: String,
    /// Disk usage of the toolchain directory in megabytes.
    pub disk_usage_mb: u64,
    /// The Rust compiler.
    pub rustc: ToolInfo,
    /// Cargo.
    pub cargo: ToolInfo,
    /// The language server.
    pub rust_analyzer: ToolInfo,
}

impl ToolchainInfo {
    /// Whether the Rust compiler or Cargo is usable.
    ///
    /// It stays `false` when only the language server is available: the
    /// language server alone cannot build anything.
    #[must_use]
    pub fn is_installed(&self) -> bool {
        self.rustc.available || self.cargo.available
    }
}
