//! Parsing real Cargo output lines into high-level [`BuildPhase`] updates.
//!
//! No percentages are invented: every transition comes directly from a line
//! Cargo printed on stdout/stderr.

use super::models::BuildPhase;

/// A parsed Cargo phase transition.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedPhase {
    pub phase: BuildPhase,
    pub detail: Option<String>,
    pub passed_count: Option<u32>,
}

/// Strips ANSI CSI escape sequences (e.g. `\x1b[1;32m`) from `input`.
#[must_use]
#[optimize(speed)]
pub fn strip_ansi(input: &str) -> String {
    if !input.contains('\x1b') {
        return input.to_string();
    }
    let mut out = String::with_capacity(input.len());
    let mut chars = input.chars().peekable();
    while let Some(ch) = chars.next() {
        if ch == '\x1b' && chars.peek() == Some(&'[') {
            chars.next();
            for next in chars.by_ref() {
                if ('@'..='~').contains(&next) {
                    break;
                }
            }
        } else {
            out.push(ch);
        }
    }
    out
}

/// Parses a single human-readable Cargo stdout/stderr line into a [`ParsedPhase`].
///
/// Returns `None` for lines that do not represent a phase change (such as
/// compiler snippets, blank lines, or `Fresh` up-to-date entries).
#[must_use]
pub fn parse_cargo_phase_line(line: &str) -> Option<ParsedPhase> {
    let cleaned = strip_ansi(line);
    let trimmed = cleaned.trim();
    if trimmed.is_empty() {
        return None;
    }

    if let Some(rest) = trimmed.strip_prefix("Updating ") {
        return Some(ParsedPhase {
            phase: BuildPhase::ResolvingDependencies,
            detail: Some(short_detail(rest)),
            passed_count: None,
        });
    }
    if let Some(rest) = trimmed.strip_prefix("Locking ") {
        return Some(ParsedPhase {
            phase: BuildPhase::ResolvingDependencies,
            detail: Some(short_detail(rest)),
            passed_count: None,
        });
    }
    if trimmed.starts_with("Resolving ") {
        return Some(ParsedPhase {
            phase: BuildPhase::ResolvingDependencies,
            detail: None,
            passed_count: None,
        });
    }

    if let Some(rest) = trimmed
        .strip_prefix("Downloading ")
        .or_else(|| trimmed.strip_prefix("Downloaded "))
    {
        return Some(ParsedPhase {
            phase: BuildPhase::Downloading,
            detail: extract_crate_name(rest),
            passed_count: None,
        });
    }

    if let Some(rest) = trimmed.strip_prefix("Checking ") {
        return Some(ParsedPhase {
            phase: BuildPhase::Checking,
            detail: extract_crate_name(rest),
            passed_count: None,
        });
    }

    if let Some(rest) = trimmed.strip_prefix("Compiling ") {
        return Some(ParsedPhase {
            phase: BuildPhase::Compiling,
            detail: extract_crate_name(rest),
            passed_count: None,
        });
    }

    if let Some(rest) = trimmed.strip_prefix("Running ") {
        return Some(ParsedPhase {
            phase: BuildPhase::Running,
            detail: extract_run_target(rest),
            passed_count: None,
        });
    }

    if let Some(rest) = trimmed.strip_prefix("test result: ok.") {
        let passed = parse_passed_count(rest);
        let detail = passed.map(|count| format!("{count} passed"));
        return Some(ParsedPhase {
            phase: BuildPhase::TestsPassed,
            detail,
            passed_count: passed,
        });
    }

    if trimmed.starts_with("note: linking")
        || trimmed.contains("linking with `")
        || trimmed.contains("ld.lld")
    {
        return Some(ParsedPhase {
            phase: BuildPhase::Linking,
            detail: None,
            passed_count: None,
        });
    }

    None
}

fn short_detail(rest: &str) -> String {
    let text = rest.trim();
    if text.len() <= 40 {
        text.to_string()
    } else {
        text.split_whitespace()
            .next()
            .map_or_else(String::new, str::to_string)
    }
}

fn extract_crate_name(rest: &str) -> Option<String> {
    let token = rest.split_whitespace().next()?;
    let trimmed = token.trim_matches(|c: char| c == '`' || c == '"' || c == ',');
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn extract_run_target(rest: &str) -> Option<String> {
    let unquoted = rest.trim().trim_matches('`');
    if let Some(after_slash) = unquoted.rsplit('/').next() {
        let target = after_slash
            .split_whitespace()
            .next()
            .unwrap_or(after_slash)
            .trim_matches(|c: char| c == '`' || c == ')');
        if !target.is_empty() {
            return Some(target.to_string());
        }
    }
    None
}

fn parse_passed_count(rest: &str) -> Option<u32> {
    let mut prev: Option<&str> = None;
    for token in rest.split_whitespace() {
        let clean = token.trim_end_matches(';');
        if clean == "passed" {
            return prev.and_then(|n| n.parse::<u32>().ok());
        }
        prev = Some(clean);
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ansi_colored_cargo_phases() {
        assert_eq!(
            parse_cargo_phase_line("\x1b[1;32m   Compiling\x1b[0m serde_derive v1.0.200"),
            Some(ParsedPhase {
                phase: BuildPhase::Compiling,
                detail: Some("serde_derive".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line("    Checking rustdroid_core v0.1.0 (/app)"),
            Some(ParsedPhase {
                phase: BuildPhase::Checking,
                detail: Some("rustdroid_core".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line(" Downloading crates ..."),
            Some(ParsedPhase {
                phase: BuildPhase::Downloading,
                detail: Some("crates".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line("  Downloaded tokio v1.40.0 (registry `crates-io`)"),
            Some(ParsedPhase {
                phase: BuildPhase::Downloading,
                detail: Some("tokio".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line("    Updating crates.io index"),
            Some(ParsedPhase {
                phase: BuildPhase::ResolvingDependencies,
                detail: Some("crates.io index".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line("     Locking 12 packages to latest compatible versions"),
            Some(ParsedPhase {
                phase: BuildPhase::ResolvingDependencies,
                detail: Some("12".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line("     Running `target/debug/hello_crab`"),
            Some(ParsedPhase {
                phase: BuildPhase::Running,
                detail: Some("hello_crab".to_string()),
                passed_count: None,
            })
        );
        assert_eq!(
            parse_cargo_phase_line("test result: ok. 24 passed; 0 failed; 0 ignored; 0 measured"),
            Some(ParsedPhase {
                phase: BuildPhase::TestsPassed,
                detail: Some("24 passed".to_string()),
                passed_count: Some(24),
            })
        );
        assert_eq!(
            parse_cargo_phase_line("note: linking with `aarch64-linux-android-clang`"),
            Some(ParsedPhase {
                phase: BuildPhase::Linking,
                detail: None,
                passed_count: None,
            })
        );
    }

    #[test]
    fn ignores_non_phase_lines() {
        assert_eq!(parse_cargo_phase_line(""), None);
        assert_eq!(parse_cargo_phase_line("       Fresh serde v1.0.200"), None);
        assert_eq!(parse_cargo_phase_line("let x = 42;"), None);
    }
}
