//! Content search across the files of a project.
//!
//! The search pipeline of `grep-searcher` (the engine of ripgrep) streams a
//! file line by line and the `grep-regex` matcher does the case folding of the
//! query with the Unicode rules of the regex engine.

use std::path::Path;

use {
    grep_matcher::Matcher,
    grep_regex::RegexMatcherBuilder,
    grep_searcher::{BinaryDetection, Searcher, SearcherBuilder, Sink, SinkMatch},
    ignore::WalkBuilder,
};

use super::{ALWAYS_SKIPPED_DIRS, MatchLocation, SearchError, SearchMatch};

/// The largest file the content search reads (4 MiB).
///
/// A source file is small; a generated blob is not searched, it would only
/// slow the search down.
pub const MAX_SEARCHED_FILE_SIZE: u64 = 4 * 1024 * 1024;

/// The longest line text that is reported.
const MAX_LINE_TEXT_LEN: usize = 400;

/// Searches `query` in the files of the project at `root`.
///
/// The walker respects the `.gitignore` rules of the project. Each matching
/// line is reported with its 1-based line and column. At most `limit` matches
/// are returned.
///
/// # Errors
///
/// Returns an error when `root` is not a directory or the query cannot be
/// compiled.
pub fn grep_project(
    root: &str,
    query: &str,
    case_sensitive: bool,
    limit: usize,
) -> Result<Vec<SearchMatch>, SearchError> {
    let root_path = Path::new(root);
    if !root_path.is_dir() {
        return Err(SearchError::NotADirectory {
            path: root.to_string(),
        });
    }

    let mut matches = Vec::new();
    if query.is_empty() || limit == 0 {
        return Ok(matches);
    }

    // The query is searched literally: the regular expression syntax of the
    // user interface is not the regex syntax of the engine.
    let query_matcher = RegexMatcherBuilder::new()
        .case_insensitive(!case_sensitive)
        .fixed_strings(true)
        .build(query)
        .map_err(|error| SearchError::Query {
            message: error.to_string(),
        })?;

    let walker = WalkBuilder::new(root_path)
        .standard_filters(true)
        // Hidden files are part of a project (.github/, .env, .cargo/): only
        // the .gitignore rules and the heavy directories are skipped.
        .hidden(false)
        // A project that is not a git repository yet still carries a
        // .gitignore: its rules are honoured as well.
        .require_git(false)
        .filter_entry(|entry| {
            entry.depth() == 0
                || !entry.file_type().is_some_and(|kind| kind.is_dir())
                || !ALWAYS_SKIPPED_DIRS
                    .iter()
                    .any(|dir| entry.file_name() == *dir)
        })
        .build();

    let mut searcher = SearcherBuilder::new()
        // A source file never contains a NUL byte: a file with one is a
        // binary file and is not searched.
        .binary_detection(BinaryDetection::quit(b'\x00'))
        .build();

    for entry in walker.flatten() {
        if !entry.file_type().is_some_and(|kind| kind.is_file()) {
            continue;
        }
        let path = entry.path();
        let Ok(metadata) = entry.metadata() else {
            // An entry that cannot be inspected is not a source file.
            continue;
        };
        if metadata.len() > MAX_SEARCHED_FILE_SIZE {
            continue;
        }
        // A path outside the root would be an absolute path in the result.
        let Ok(relative) = path.strip_prefix(root_path) else {
            continue;
        };

        let mut sink = MatchSink {
            matcher: &query_matcher,
            relative: relative.to_string_lossy().into_owned(),
            limit,
            matches: &mut matches,
        };
        // An unreadable file is not a source file: its error does not abort
        // the search of the other files.
        let _ = searcher.search_path(&query_matcher, path, &mut sink);
        if matches.len() >= limit {
            break;
        }
    }

    Ok(matches)
}

/// Collects the matching lines of one file, bounded by the limit.
struct MatchSink<'a> {
    /// The matcher that locates the match inside a matching line.
    matcher: &'a grep_regex::RegexMatcher,
    /// The path of the searched file, relative to the root.
    relative: String,
    /// The maximum number of matches of the whole search.
    limit: usize,
    /// The matches of the whole search, shared with the other sinks.
    matches: &'a mut Vec<SearchMatch>,
}

impl Sink for MatchSink<'_> {
    type Error = std::io::Error;

    fn matched(&mut self, _searcher: &Searcher, mat: &SinkMatch<'_>) -> Result<bool, Self::Error> {
        // A line that is not valid UTF-8 is not a source line.
        let Ok(line) = std::str::from_utf8(mat.bytes()) else {
            return Ok(true);
        };
        let line = line.trim_end_matches(['\r', '\n']);

        // The matcher reports the byte offset in the original text: the
        // lowercase mapping of the query never shifts the column.
        let Ok(Some(found)) = self.matcher.find(line.as_bytes()) else {
            return Ok(true);
        };

        self.matches.push(SearchMatch {
            path: self.relative.clone(),
            location: MatchLocation::Line {
                line: u32::try_from(mat.line_number().unwrap_or(1)).unwrap_or(u32::MAX),
                // The column is a 1-based character offset, so the UI can map
                // it onto the rendered line.
                column: u32::try_from(line[..found.start()].chars().count())
                    .unwrap_or(u32::MAX)
                    .saturating_add(1),
            },
            line_text: truncate_line(line),
            score: None,
        });

        Ok(self.matches.len() < self.limit)
    }
}

/// Shortens a line for the result list.
fn truncate_line(line: &str) -> String {
    let trimmed = line.trim_end();
    if trimmed.chars().count() <= MAX_LINE_TEXT_LEN {
        return trimmed.to_string();
    }
    let shortened: String = trimmed.chars().take(MAX_LINE_TEXT_LEN).collect();
    format!("{shortened}…")
}

#[cfg(test)]
mod tests {
    use {super::*, std::fs};

    fn project() -> tempfile::TempDir {
        let dir = tempfile::tempdir().expect("a temporary directory");
        fs::create_dir_all(dir.path().join("src")).expect("a directory");
        fs::write(
            dir.path().join("src/main.rs"),
            "fn main() {\n    println!(\"Hello\");\n}\n",
        )
        .expect("a file");
        fs::write(dir.path().join("src/lib.rs"), "pub fn hello() {}\n").expect("a file");
        fs::write(dir.path().join(".gitignore"), "target/\n").expect("a file");
        fs::create_dir_all(dir.path().join("target")).expect("a directory");
        fs::write(dir.path().join("target/generated.rs"), "hello\n").expect("a file");
        dir
    }

    #[test]
    fn test_finds_every_matching_line_with_position() {
        let dir = project();

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 100).expect("the matches");

        // main.rs and lib.rs contain one match each, the ignored build output
        // is never searched.
        assert_eq!(matches.len(), 2);
        assert!(
            matches
                .iter()
                .all(|matched| !matched.path.starts_with("target/"))
        );
        let lib_match = matches
            .iter()
            .find(|matched| matched.path == "src/lib.rs")
            .expect("the match in lib.rs");
        assert_eq!(
            lib_match.location,
            MatchLocation::Line { line: 1, column: 8 }
        );
    }

    #[test]
    fn test_honours_the_case() {
        let dir = project();

        let sensitive =
            grep_project(&dir.path().to_string_lossy(), "Hello", true, 100).expect("the matches");
        let insensitive =
            grep_project(&dir.path().to_string_lossy(), "Hello", false, 100).expect("the matches");

        assert_eq!(sensitive.len(), 1);
        assert!(insensitive.len() > sensitive.len());
    }

    #[test]
    fn test_respects_the_limit() {
        let dir = project();

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 1).expect("the matches");

        assert_eq!(matches.len(), 1);
    }

    #[test]
    fn test_an_empty_query_matches_nothing() {
        let dir = project();

        let matches =
            grep_project(&dir.path().to_string_lossy(), "", false, 10).expect("the matches");

        assert!(matches.is_empty());
    }

    #[test]
    fn test_the_query_is_searched_literally() {
        let dir = project();

        // `.` is a regex wildcard, but the user searched for a literal dot.
        let matches =
            grep_project(&dir.path().to_string_lossy(), "fn main() {", false, 10).expect("matches");

        assert_eq!(matches.len(), 1);
        assert_eq!(
            matches[0].location,
            MatchLocation::Line { line: 1, column: 1 }
        );
    }

    #[test]
    fn test_the_column_counts_characters_not_bytes() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        // The `é` is two bytes but one character: a byte offset would report
        // column 11, the character offset is 10.
        fs::write(dir.path().join("unicode.rs"), "// héllo hello\n").expect("a file");

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", true, 10).expect("the matches");

        assert_eq!(matches.len(), 1);
        let MatchLocation::Line { line, column } = matches[0].location else {
            panic!("a content match has a line location");
        };
        assert_eq!(line, 1);
        assert_eq!(column, 10);
    }

    #[test]
    fn test_the_case_insensitive_offset_refers_to_the_original_text() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        // The lowercasing of `İ` is longer than the character itself: the
        // reported column must still point at the `hello` of the original.
        fs::write(dir.path().join("turkish.rs"), "İ hello\n").expect("a file");

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 10).expect("the matches");

        assert_eq!(matches.len(), 1);
        assert_eq!(
            matches[0].location,
            MatchLocation::Line { line: 1, column: 3 }
        );
    }

    #[test]
    fn test_a_crlf_line_is_reported_without_the_carriage_return() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        fs::write(dir.path().join("crlf.rs"), "one\r\ntwo hello\r\n").expect("a file");

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 10).expect("the matches");

        assert_eq!(matches.len(), 1);
        assert_eq!(
            matches[0].location,
            MatchLocation::Line { line: 2, column: 5 }
        );
        assert_eq!(matches[0].line_text, "two hello");
    }

    #[test]
    fn test_a_binary_file_is_skipped() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        // The file is valid UTF-8 after the NUL and contains the query: only
        // the binary detection can keep it out of the results.
        fs::write(dir.path().join("binary.bin"), b"\0hello\n").expect("a file");
        fs::write(dir.path().join("text.rs"), "hello\n").expect("a file");

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 10).expect("the matches");

        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].path, "text.rs");
    }

    #[test]
    fn test_a_zero_limit_matches_nothing() {
        let dir = project();

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 0).expect("the matches");

        assert!(matches.is_empty());
    }

    #[test]
    fn test_an_oversized_file_is_skipped() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let oversized = usize::try_from(MAX_SEARCHED_FILE_SIZE).expect("the limit fits") + 1;
        let content = format!("hello\n{}", "x".repeat(oversized));
        fs::write(dir.path().join("huge.rs"), content).expect("a file");

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 10).expect("the matches");

        assert!(matches.is_empty(), "the file is larger than the limit");
    }

    #[test]
    fn test_a_long_line_is_truncated() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let long = "x".repeat(MAX_LINE_TEXT_LEN + 50);
        fs::write(dir.path().join("long.rs"), format!("hello {long}\n")).expect("a file");

        let matches =
            grep_project(&dir.path().to_string_lossy(), "hello", false, 10).expect("the matches");

        assert_eq!(matches.len(), 1);
        let text = &matches[0].line_text;
        assert!(text.ends_with('…'), "the truncated line is marked: {text}");
        assert_eq!(text.chars().count(), MAX_LINE_TEXT_LEN + 1);
    }

    #[test]
    fn test_a_missing_root_is_an_error() {
        let error = grep_project("/definitely/not/here", "x", false, 10).expect_err("an error");

        assert!(matches!(error, SearchError::NotADirectory { .. }));
    }
}
