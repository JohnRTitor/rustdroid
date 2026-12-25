//! Text positions and ranges shared by the editor, the build parser and the
//! language server.

use serde::{Deserialize, Serialize};

/// A position in a text.
///
/// Lines and columns are 1-based: the language server reports 0-based
/// positions and converts them at its boundary.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TextPosition {
    /// The 1-based line.
    pub line: u32,
    /// The 1-based column.
    pub column: u32,
}

impl TextPosition {
    /// A position at [line] and [column].
    #[must_use]
    pub const fn new(line: u32, column: u32) -> Self {
        Self { line, column }
    }
}

/// A range of a text.
///
/// The start is inclusive, the end is exclusive (the convention of the
/// language server protocol and of the compiler spans).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TextRange {
    /// The first position of the range.
    pub start: TextPosition,
    /// The position after the last character of the range.
    pub end: TextPosition,
}

impl TextRange {
    /// A range from [start] to [end].
    #[must_use]
    pub const fn new(start: TextPosition, end: TextPosition) -> Self {
        Self { start, end }
    }
}
