use cargo_metadata::{
    Message,
    diagnostic::{DiagnosticLevel, DiagnosticSpan},
};

use rustdroid_runtime::text::{TextPosition, TextRange};

use super::models::{CompilerLevel, CompilerMessage};

/// Parse a raw line from `cargo --message-format=json`.
/// Returns `Some(CompilerMessage)` if line is a `compiler-message`.
#[must_use]
pub fn parse_cargo_json_line(line: &str) -> Option<CompilerMessage> {
    let Message::CompilerMessage(compiler_message) = serde_json::from_str::<Message>(line).ok()?
    else {
        return None;
    };

    let diagnostic = compiler_message.message;
    let span = diagnostic
        .spans
        .iter()
        .find(|span| span.is_primary)
        .or_else(|| diagnostic.spans.first());

    Some(CompilerMessage {
        level: level_of(diagnostic.level),
        message: diagnostic.message,
        file_path: span.map(|span| span.file_name.clone()),
        range: TextRange::new(
            TextPosition::new(
                position(span, |span| span.line_start),
                position(span, |span| span.column_start),
            ),
            TextPosition::new(
                position(span, |span| span.line_end),
                position(span, |span| span.column_end),
            ),
        ),
        rendered: diagnostic.rendered,
    })
}

/// The level of a diagnostic.
fn level_of(level: DiagnosticLevel) -> CompilerLevel {
    match level {
        DiagnosticLevel::Ice => CompilerLevel::Ice,
        DiagnosticLevel::Warning => CompilerLevel::Warning,
        DiagnosticLevel::FailureNote => CompilerLevel::FailureNote,
        DiagnosticLevel::Note => CompilerLevel::Note,
        DiagnosticLevel::Help => CompilerLevel::Help,
        // `Error` and the levels of a newer cargo: report them as errors
        // rather than dropping the diagnostic.
        _ => CompilerLevel::Error,
    }
}

/// The 1-based position of [span], 1 when there is no span.
///
/// The positions of the protocol are `usize`, the editor works with `u32`.
fn position(span: Option<&DiagnosticSpan>, field: impl Fn(&DiagnosticSpan) -> usize) -> u32 {
    span.map_or(1, |span| u32::try_from(field(span)).unwrap_or(u32::MAX))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_compiler_message() {
        let json_line = r#"{
            "reason": "compiler-message",
            "package_id": "rustdroid 0.1.0",
            "target": {"name": "rustdroid", "kind": ["bin"], "src_path": "src/main.rs"},
            "message": {
                "rendered": "error[E0425]: cannot find value `x` in this scope\n",
                "message": "cannot find value `x` in this scope",
                "level": "error",
                "code": null,
                "spans": [
                    {
                        "file_name": "src/main.rs",
                        "byte_start": 20,
                        "byte_end": 21,
                        "line_start": 2,
                        "line_end": 2,
                        "column_start": 5,
                        "column_end": 6,
                        "is_primary": true,
                        "text": [],
                        "label": null,
                        "suggested_replacement": null,
                        "suggestion_applicability": null,
                        "expansion": null
                    }
                ],
                "children": []
            }
        }"#;

        let parsed = parse_cargo_json_line(json_line).expect("Failed to parse json line");
        assert_eq!(parsed.level, CompilerLevel::Error);
        assert_eq!(parsed.message, "cannot find value `x` in this scope");
        assert_eq!(
            parsed.rendered.as_deref(),
            Some("error[E0425]: cannot find value `x` in this scope\n")
        );
        assert_eq!(parsed.file_path, Some("src/main.rs".to_string()));
        assert_eq!(parsed.range.start.line, 2);
        assert_eq!(parsed.range.start.column, 5);
    }

    #[test]
    fn test_the_primary_span_is_preferred_over_the_first() {
        let json_line = r#"{
            "reason": "compiler-message",
            "package_id": "rustdroid 0.1.0",
            "target": {"name": "rustdroid", "kind": ["bin"], "src_path": "src/main.rs"},
            "message": {
                "message": "boom",
                "level": "error",
                "spans": [
                    {
                        "file_name": "src/first.rs",
                        "byte_start": 0,
                        "byte_end": 1,
                        "line_start": 1,
                        "line_end": 1,
                        "column_start": 1,
                        "column_end": 2,
                        "is_primary": false,
                        "text": []
                    },
                    {
                        "file_name": "src/primary.rs",
                        "byte_start": 4,
                        "byte_end": 5,
                        "line_start": 4,
                        "line_end": 5,
                        "column_start": 2,
                        "column_end": 3,
                        "is_primary": true,
                        "text": []
                    }
                ],
                "children": []
            }
        }"#;

        let parsed = parse_cargo_json_line(json_line).expect("a compiler message");

        assert_eq!(parsed.file_path, Some("src/primary.rs".to_string()));
        assert_eq!(parsed.range.start.line, 4);
        assert_eq!(parsed.range.end.line, 5);
        assert_eq!(parsed.range.start.column, 2);
        assert_eq!(parsed.range.end.column, 3);
    }

    #[test]
    fn test_a_message_without_spans_keeps_the_defaults() {
        let json_line = r#"{"reason": "compiler-message", "package_id": "rustdroid 0.1.0", "target": {"name": "rustdroid", "kind": ["bin"], "src_path": "src/main.rs"}, "message": {"message": "boom", "level": "warning", "spans": [], "children": []}}"#;

        let parsed = parse_cargo_json_line(json_line).expect("a compiler message");

        assert_eq!(parsed.level, CompilerLevel::Warning);
        assert_eq!(parsed.file_path, None);
        assert_eq!(parsed.range.start.line, 1);
        assert_eq!(parsed.range.end.line, 1);
        assert_eq!(parsed.range.start.column, 1);
        assert_eq!(parsed.range.end.column, 1);
    }

    #[test]
    fn test_ignore_artifact_message() {
        let json_line = r#"{"reason": "compiler-artifact", "package_id": "test"}"#;
        assert!(parse_cargo_json_line(json_line).is_none());
    }

    #[test]
    fn test_every_diagnostic_level_is_named() {
        for (level, expected) in [
            ("error", "error"),
            ("warning", "warning"),
            ("note", "note"),
            ("help", "help"),
            ("failure-note", "failure-note"),
            (
                "error: internal compiler error",
                "error: internal compiler error",
            ),
        ] {
            let json_line = format!(
                r#"{{"reason": "compiler-message", "package_id": "rustdroid 0.1.0", "target": {{"name": "rustdroid", "kind": ["bin"], "src_path": "src/main.rs"}}, "message": {{"message": "boom", "level": "{level}", "spans": [], "children": []}}}}"#
            );

            let parsed = parse_cargo_json_line(&json_line).expect("a compiler message");

            assert_eq!(parsed.level.as_str(), expected, "the level {level}");
        }
    }
}
