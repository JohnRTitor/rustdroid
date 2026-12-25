//! Fast project search: a `.gitignore`-aware file walker, a fuzzy matcher for
//! Quick Open, a content grep and a debounced file system watcher.
//!
//! The heavy lifting is done by `ignore` (the walker of ripgrep),
//! `nucleo-matcher` (the fuzzy matcher of Helix) and `notify` (the native file
//! system watcher).

pub mod fuzzy;
pub mod grep;
pub mod walker;
pub mod watcher;

pub use {fuzzy::*, grep::*, walker::*, watcher::*};

use thiserror::Error;

/// Where a [`SearchMatch`] was found.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MatchLocation {
    /// A match of the file path itself (a fuzzy file match).
    File,
    /// A match inside the content of the file, with 1-based line and column.
    Line {
        /// The 1-based line.
        line: u32,
        /// The 1-based column.
        column: u32,
    },
}

/// A match of a project search.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SearchMatch {
    /// The path of the file, relative to the search root.
    pub path: String,
    /// Where the match was found: the path or a line of the content.
    pub location: MatchLocation,
    /// The text of the matching line (truncated for very long lines).
    pub line_text: String,
    /// The score of a fuzzy match, `None` for a content match.
    pub score: Option<u32>,
}

/// The kind of a file system event.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum FsEventKind {
    /// A path was created.
    Created,
    /// A path was modified.
    Modified,
    /// A path was removed.
    Removed,
    /// A path was renamed.
    Renamed,
}

/// A debounced file system event.
///
/// The raw events of one change (a save produces several) are merged into one
/// event per kind: `paths` are the affected paths of that kind, without
/// duplicates.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FsEvent {
    /// The kind of the event.
    pub kind: FsEventKind,
    /// The affected paths.
    pub paths: Vec<String>,
}

/// Errors of the search module.
#[derive(Debug, Error)]
pub enum SearchError {
    /// The search root is not a directory.
    #[error("The directory {path} does not exist")]
    NotADirectory {
        /// The requested path.
        path: String,
    },
    /// The file system could not be watched.
    #[error("The file system could not be watched: {message}")]
    Watch {
        /// The reason of the failure.
        message: String,
    },
    /// The search query could not be compiled.
    #[error("The search query is invalid: {message}")]
    Query {
        /// The reason of the failure.
        message: String,
    },
}

/// The directories that are never searched, even when `.gitignore` does not
/// exclude them.
pub(crate) const ALWAYS_SKIPPED_DIRS: [&str; 4] = ["target", "node_modules", ".git", "build"];
