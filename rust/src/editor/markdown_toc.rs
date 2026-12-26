//! Table of contents extraction from Markdown.
//!
//! The parser is the CommonMark/GFM parser of `pulldown-cmark`, so a `#`
//! inside a fenced code block is not a heading, setext headings are
//! recognised and the line of a heading is exact even for CRLF documents.

use pulldown_cmark::{Event, HeadingLevel, Parser, Tag, TagEnd};

/// A heading of a Markdown document.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MarkdownHeading {
    /// The level of the heading (1 for `#`, 2 for `##`, …).
    pub level: u8,
    /// The plain text of the heading.
    pub title: String,
    /// The 1-based line of the heading in the source.
    pub line: u32,
}

/// Extracts the headings of `markdown` in document order.
#[must_use]
#[optimize(speed)]
pub fn extract_toc(markdown: &str) -> Vec<MarkdownHeading> {
    let mut headings = Vec::new();
    // The heading that is currently being parsed: level, title, byte offset.
    let mut current: Option<(u8, String, usize)> = None;
    // The offsets of the parser increase, so the lines are counted once for
    // the whole document instead of once per heading.
    let mut lines = LineCounter::new(markdown);

    for (event, range) in Parser::new(markdown).into_offset_iter() {
        match event {
            Event::Start(Tag::Heading { level, .. }) => {
                current = Some((heading_level(level), String::new(), range.start));
            }
            Event::End(TagEnd::Heading(_)) => {
                if let Some((level, title, offset)) = current.take() {
                    headings.push(MarkdownHeading {
                        level,
                        title: title.trim().to_string(),
                        line: lines.line_of(offset),
                    });
                }
            }
            Event::Text(text) | Event::Code(text) => {
                if let Some((_, title, _)) = current.as_mut() {
                    title.push_str(&text);
                }
            }
            Event::SoftBreak | Event::HardBreak => {
                if let Some((_, title, _)) = current.as_mut() {
                    title.push(' ');
                }
            }
            _ => {}
        }
    }

    headings
}

/// The numeric level of a heading.
fn heading_level(level: HeadingLevel) -> u8 {
    match level {
        HeadingLevel::H1 => 1,
        HeadingLevel::H2 => 2,
        HeadingLevel::H3 => 3,
        HeadingLevel::H4 => 4,
        HeadingLevel::H5 => 5,
        HeadingLevel::H6 => 6,
    }
}

/// Counts the lines of a document once, for increasing byte offsets.
struct LineCounter<'a> {
    source: &'a [u8],
    offset: usize,
    line: u32,
}

impl<'a> LineCounter<'a> {
    fn new(source: &'a str) -> Self {
        Self {
            source: source.as_bytes(),
            offset: 0,
            line: 1,
        }
    }

    /// The 1-based line of the byte [target].
    ///
    /// The line endings are the ones of CommonMark: `\n`, `\r\n` and a lone
    /// `\r` all start a new line.
    #[optimize(speed)]
    fn line_of(&mut self, target: usize) -> u32 {
        let target = target.min(self.source.len());
        while self.offset < target {
            match self.source[self.offset] {
                b'\n' => {
                    self.line += 1;
                    self.offset += 1;
                }
                b'\r' => {
                    self.line += 1;
                    self.offset += if self.source.get(self.offset + 1) == Some(&b'\n') {
                        2
                    } else {
                        1
                    };
                }
                _ => self.offset += 1,
            }
        }
        self.line
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_extracts_the_headings_in_order() {
        let markdown = "# Title\n\nSome text.\n\n## Section\n\n### Deep\n";

        let headings = extract_toc(markdown);

        assert_eq!(
            headings,
            vec![
                MarkdownHeading {
                    level: 1,
                    title: "Title".to_string(),
                    line: 1
                },
                MarkdownHeading {
                    level: 2,
                    title: "Section".to_string(),
                    line: 5
                },
                MarkdownHeading {
                    level: 3,
                    title: "Deep".to_string(),
                    line: 7
                },
            ]
        );
    }

    #[test]
    fn test_ignores_a_hash_inside_a_code_fence() {
        let markdown = "# Real\n```rust\n# not a heading\n```\n## Also real\n";

        let headings = extract_toc(markdown);

        assert_eq!(headings.len(), 2);
        assert_eq!(headings[0].title, "Real");
        assert_eq!(headings[1].title, "Also real");
    }

    #[test]
    fn test_recognises_setext_headings() {
        let markdown = "Title\n=====\n\nSubtitle\n--------\n";

        let headings = extract_toc(markdown);

        assert_eq!(headings.len(), 2);
        assert_eq!(headings[0].level, 1);
        assert_eq!(headings[0].title, "Title");
        assert_eq!(headings[1].level, 2);
        assert_eq!(headings[1].title, "Subtitle");
    }

    #[test]
    fn test_flattens_inline_markup() {
        let markdown = "## The `code` and *emphasis*\n";

        let headings = extract_toc(markdown);

        assert_eq!(headings.len(), 1);
        assert_eq!(headings[0].title, "The code and emphasis");
    }

    #[test]
    fn test_a_document_without_headings_has_an_empty_toc() {
        assert!(extract_toc("Just a paragraph.\n").is_empty());
        assert!(extract_toc("").is_empty());
    }

    #[test]
    fn test_the_line_is_exact_for_crlf_documents() {
        let markdown = "line\r\n# Heading\r\n";

        let headings = extract_toc(markdown);

        assert_eq!(headings.len(), 1);
        assert_eq!(headings[0].line, 2);
    }

    #[test]
    fn test_the_line_is_exact_for_cr_only_documents() {
        // Classic Mac line endings: CommonMark treats a lone \r as a line end.
        let markdown = "line\r# Heading\r";

        let headings = extract_toc(markdown);

        assert_eq!(headings.len(), 1);
        assert_eq!(headings[0].line, 2);
    }
}
