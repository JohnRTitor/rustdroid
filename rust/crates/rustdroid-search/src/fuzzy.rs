//! Fuzzy ranking of the project files for Quick Open.
//!
//! The matcher is the one of Helix (`nucleo-matcher`): it understands the
//! path separators as word boundaries, so `edctr` ranks `editor/controller.rs`
//! above an unrelated file with the same letters.

use nucleo_matcher::{Config, Matcher, Utf32Str};

/// A ranked file of a fuzzy search.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FuzzyMatch {
    /// The path of the file.
    pub path: String,
    /// The score of the match, higher is better.
    pub score: u32,
    /// The positions of the matched characters in `path`, as grapheme
    /// indices.
    pub indices: Vec<u32>,
}

/// Ranks `candidates` against `query` and returns the best `limit` matches.
///
/// An empty query keeps the order of the candidates. Ties keep the
/// lexicographic order of the paths, so the result is deterministic.
#[must_use]
#[optimize(speed)]
pub fn fuzzy_rank_files(candidates: Vec<String>, query: &str, limit: usize) -> Vec<FuzzyMatch> {
    let query = query.trim();
    if query.is_empty() {
        return candidates
            .into_iter()
            .take(limit)
            .map(|path| FuzzyMatch {
                path,
                score: 0,
                indices: Vec::new(),
            })
            .collect();
    }

    let mut config = Config::DEFAULT;
    config.set_match_paths();
    let mut matcher = Matcher::new(config);

    let mut scored: Vec<FuzzyMatch> = candidates
        .into_iter()
        .filter_map(|path| {
            let mut haystack_buf = Vec::new();
            let mut needle_buf = Vec::new();
            let haystack = Utf32Str::new(&path, &mut haystack_buf);
            let needle = Utf32Str::new(query, &mut needle_buf);
            let mut indices = Vec::new();
            matcher
                .fuzzy_indices(haystack, needle, &mut indices)
                .map(|score| FuzzyMatch {
                    path,
                    score: u32::from(score),
                    indices,
                })
        })
        .collect();

    scored.sort_by(|a, b| b.score.cmp(&a.score).then_with(|| a.path.cmp(&b.path)));
    scored.truncate(limit);
    scored
}

#[cfg(test)]
mod tests {
    use super::*;

    fn candidates() -> Vec<String> {
        vec![
            "src/editor/controller.rs".to_string(),
            "src/terminal/manager.rs".to_string(),
            "README.md".to_string(),
            "src/editor/models.rs".to_string(),
        ]
    }

    #[test]
    fn test_ranks_a_contiguous_match_above_a_gapped_one() {
        let candidates = vec![
            "a_b_c.rs".to_string(),
            "abc.rs".to_string(),
            "zzz.rs".to_string(),
        ];

        let ranked = fuzzy_rank_files(candidates, "abc", 10);

        assert_eq!(ranked.len(), 2, "only the matching files are ranked");
        assert_eq!(ranked[0].path, "abc.rs");
        assert_eq!(ranked[1].path, "a_b_c.rs");
    }

    #[test]
    fn test_excludes_the_files_that_do_not_match() {
        let ranked = fuzzy_rank_files(candidates(), "zzz", 10);

        assert!(ranked.is_empty());
    }

    #[test]
    fn test_an_empty_query_keeps_the_order_and_the_limit() {
        let ranked = fuzzy_rank_files(candidates(), "  ", 2);

        assert_eq!(ranked.len(), 2);
        assert_eq!(ranked[0].path, "src/editor/controller.rs");
        assert_eq!(ranked[1].path, "src/terminal/manager.rs");
        assert_eq!(ranked[0].score, 0);
    }

    #[test]
    fn test_reports_the_matched_indices() {
        let ranked = fuzzy_rank_files(vec!["src/main.rs".to_string()], "main", 10);

        let matched = &ranked[0];
        assert!(!matched.indices.is_empty());
        // `main` starts at the fifth character of the path.
        assert_eq!(matched.indices[0], 4);
    }

    #[test]
    fn test_the_limit_is_applied_after_the_ranking() {
        let ranked = fuzzy_rank_files(candidates(), "s", 1);

        assert_eq!(ranked.len(), 1);
    }
}
