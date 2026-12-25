use serde::{Deserialize, Serialize};

use rustdroid_runtime::text::TextRange;

/// LSP completion item kind matching standard LSP 3.17 enumeration.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum LspCompletionKind {
    Text = 1,
    Method = 2,
    Function = 3,
    Constructor = 4,
    Field = 5,
    #[default]
    Variable = 6,
    Class = 7,
    Interface = 8,
    Module = 9,
    Property = 10,
    Unit = 11,
    Value = 12,
    Enum = 13,
    Keyword = 14,
    Snippet = 15,
    Color = 16,
    File = 17,
    Reference = 18,
    Folder = 19,
    EnumMember = 20,
    Constant = 21,
    Struct = 22,
    Event = 23,
    Operator = 24,
    TypeParameter = 25,
}

impl LspCompletionKind {
    /// Maps an LSP 3.17 numeric completion item kind code.
    ///
    /// Unknown codes fall back to [`Self::Text`] (1), the LSP default.
    #[must_use]
    pub const fn from_code(code: u32) -> Self {
        match code {
            2 => Self::Method,
            3 => Self::Function,
            4 => Self::Constructor,
            5 => Self::Field,
            6 => Self::Variable,
            7 => Self::Class,
            8 => Self::Interface,
            9 => Self::Module,
            10 => Self::Property,
            11 => Self::Unit,
            12 => Self::Value,
            13 => Self::Enum,
            14 => Self::Keyword,
            15 => Self::Snippet,
            16 => Self::Color,
            17 => Self::File,
            18 => Self::Reference,
            19 => Self::Folder,
            20 => Self::EnumMember,
            21 => Self::Constant,
            22 => Self::Struct,
            23 => Self::Event,
            24 => Self::Operator,
            25 => Self::TypeParameter,
            _ => Self::Text,
        }
    }
}

/// Completion suggestion returned by rust-analyzer.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspCompletionItem {
    pub label: String,
    pub kind: LspCompletionKind,
    pub detail: Option<String>,
    pub documentation: Option<String>,
    pub insert_text: Option<String>,
}

/// Diagnostic problem severity matching standard LSP enumeration.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum LspDiagnosticSeverity {
    Error = 1,
    Warning = 2,
    Information = 3,
    Hint = 4,
}

impl LspDiagnosticSeverity {
    /// Maps an LSP numeric diagnostic severity code.
    ///
    /// Unknown codes fall back to [`Self::Error`] (1), matching the editor.
    #[must_use]
    pub const fn from_code(code: u32) -> Self {
        match code {
            2 => Self::Warning,
            3 => Self::Information,
            4 => Self::Hint,
            _ => Self::Error,
        }
    }

    /// The name of the severity, with the spelling of the editor.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Error => "error",
            Self::Warning => "warning",
            Self::Information => "info",
            Self::Hint => "hint",
        }
    }
}

/// Problem report emitted by rust-analyzer or compiler.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspDiagnostic {
    pub file_path: String,
    pub range: TextRange,
    pub severity: LspDiagnosticSeverity,
    pub message: String,
    pub source: Option<String>,
    pub code: Option<String>,
}

/// The complete diagnostics snapshot of one file.
///
/// An empty [diagnostics] list clears the file.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspDiagnosticsUpdate {
    pub file_path: String,
    pub diagnostics: Vec<LspDiagnostic>,
}

/// Operational state of the rust-analyzer language server.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum LspServerStatus {
    Stopped,
    Starting,
    Ready,
    Crashed,
}

/// Hover documentation returned by `textDocument/hover`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspHoverInfo {
    pub markdown: String,
    pub range: Option<TextRange>,
}

/// Source location returned by definition/references requests.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspLocation {
    pub file_path: String,
    pub range: TextRange,
}

/// Single text edit returned by code actions or rename requests.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspTextEdit {
    pub range: TextRange,
    pub new_text: String,
}

/// Edits belonging to one file.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspFileEdit {
    pub file_path: String,
    pub edits: Vec<LspTextEdit>,
}

/// Quick fix or refactor action returned by `textDocument/codeAction`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspCodeAction {
    pub title: String,
    pub kind: Option<String>,
    pub is_preferred: bool,
    pub edits: Vec<LspFileEdit>,
}

/// Signature help info returned by `textDocument/signatureHelp`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspSignatureHelp {
    pub label: String,
    pub documentation: Option<String>,
    pub parameters: Vec<String>,
    pub active_parameter: Option<u32>,
}

/// Outline symbol returned by `textDocument/documentSymbol`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspDocumentSymbol {
    pub name: String,
    pub detail: Option<String>,
    pub kind: u32,
    pub range: TextRange,
    pub selection_range: TextRange,
    pub children: Vec<LspDocumentSymbol>,
}

/// Occurrence highlight returned by `textDocument/documentHighlight`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspDocumentHighlight {
    pub range: TextRange,
    pub kind: u32,
}

/// Inline type/parameter hint returned by `textDocument/inlayHint`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspInlayHint {
    pub position: rustdroid_runtime::text::TextPosition,
    pub label: String,
    pub kind: u32,
}

/// Decoded semantic token positioned with 0-based line and UTF-16 start column.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspSemanticTokenData {
    pub line: u32,
    pub start_char: u32,
    pub length: u32,
    pub token_type: u32,
    pub token_modifiers: u32,
}

/// Full semantic tokens response paired with the server legend.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LspSemanticTokensResult {
    pub legend_types: Vec<String>,
    pub legend_modifiers: Vec<String>,
    pub tokens: Vec<LspSemanticTokenData>,
}

#[cfg(test)]
mod tests {
    use super::{LspCompletionKind, LspDiagnosticSeverity};

    #[test]
    fn test_severity_from_code_maps_known_and_defaults_to_error() {
        assert_eq!(
            LspDiagnosticSeverity::from_code(1),
            LspDiagnosticSeverity::Error
        );
        assert_eq!(
            LspDiagnosticSeverity::from_code(2),
            LspDiagnosticSeverity::Warning
        );
        assert_eq!(
            LspDiagnosticSeverity::from_code(3),
            LspDiagnosticSeverity::Information
        );
        assert_eq!(
            LspDiagnosticSeverity::from_code(4),
            LspDiagnosticSeverity::Hint
        );
        assert_eq!(
            LspDiagnosticSeverity::from_code(99),
            LspDiagnosticSeverity::Error
        );
    }

    #[test]
    fn test_completion_kind_from_code_maps_known_and_defaults_to_text() {
        assert_eq!(LspCompletionKind::from_code(1), LspCompletionKind::Text);
        assert_eq!(LspCompletionKind::from_code(3), LspCompletionKind::Function);
        assert_eq!(LspCompletionKind::from_code(15), LspCompletionKind::Snippet);
        assert_eq!(
            LspCompletionKind::from_code(25),
            LspCompletionKind::TypeParameter
        );
        assert_eq!(LspCompletionKind::from_code(999), LspCompletionKind::Text);
    }
}
