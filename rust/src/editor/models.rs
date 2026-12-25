use serde::{Deserialize, Serialize};

/// Whether a [`FileEntry`] is a directory or a file, carrying only the fields
/// that apply to that variant.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum FileEntryKind {
    Dir {
        children: Vec<FileEntry>,
    },
    File {
        size_bytes: u64,
        extension: Option<String>,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileEntry {
    pub name: String,
    pub path: String,
    pub kind: FileEntryKind,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EditorOpenFile {
    pub path: String,
    pub name: String,
    pub content: String,
    pub language: String,
    pub is_dirty: bool,
}
