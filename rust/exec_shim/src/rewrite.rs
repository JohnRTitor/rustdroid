//! Pure path and shebang rewriting of the exec interposer.
//!
//! Everything here runs without a heap and without a syscall: the caller
//! provides the "does this path exist" test, so the logic is unit-tested on
//! the host.

/// The longest path the shim handles.
pub const MAX_PATH: usize = 4096;

/// The longest shebang line that is parsed.
pub const MAX_SHEBANG: usize = 256;

/// The shell of Android.
pub const SYSTEM_SHELL: &[u8] = b"/system/bin/sh";

/// The dynamic linker of Android used to execute binaries stored in app-data
/// directories where `SELinux` forbids direct `execute_no_trans`.
pub const SYSTEM_LINKER: &[u8] = b"/system/bin/linker64";

/// Prefixes whose executables may be run directly without going through
/// [`SYSTEM_LINKER`].
const DIRECT_EXEC_PREFIXES: [&[u8]; 6] = [
    b"/system/",
    b"/system_ext/",
    b"/vendor/",
    b"/odm/",
    b"/product/",
    b"/apex/",
];

/// Whether `path` lies inside a read-only system partition where direct
/// `execve` is allowed under Android 10+ W^X `SELinux` rules.
///
/// Paths containing `..` components are treated conservatively as non-system so
/// they cannot bypass the check via traversal (e.g. `/system/../data/...`).
#[must_use]
pub fn is_direct_exec_path(path: &[u8]) -> bool {
    if !DIRECT_EXEC_PREFIXES
        .iter()
        .any(|prefix| path.starts_with(prefix))
    {
        return false;
    }
    !path.split(|byte| *byte == b'/').any(|part| part == b"..")
}

/// Whether `header` begins with an ELF64 magic header.
#[must_use]
pub fn is_elf64(header: &[u8]) -> bool {
    header.len() >= 5 && &header[..4] == b"\x7fELF" && header[4] == 2
}

/// Resolves `path` against `cwd` when `path` is relative and normalizes `.`
/// and `..` components into `out`.
///
/// Returns the length written into `out`, or `None` when the result does not
/// fit.
pub fn resolve_abs_path(out: &mut [u8], cwd: &[u8], path: &[u8]) -> Option<usize> {
    let mut len = 0usize;
    if !path.starts_with(b"/") {
        if !cwd.starts_with(b"/") {
            return None;
        }
        len = append_normalized(out, len, cwd)?;
    }
    len = append_normalized(out, len, path)?;
    if len == 0 {
        if out.is_empty() {
            return None;
        }
        out[0] = b'/';
        len = 1;
    }
    Some(len)
}

fn append_normalized(out: &mut [u8], mut len: usize, segment: &[u8]) -> Option<usize> {
    for part in segment.split(|byte| *byte == b'/') {
        if part.is_empty() || part == b"." {
            continue;
        }
        if part == b".." {
            if let Some(slash) = out[..len].iter().rposition(|byte| *byte == b'/') {
                len = slash;
            } else {
                len = 0;
            }
            continue;
        }
        let next = len.checked_add(1)?.checked_add(part.len())?;
        if next > out.len() {
            return None;
        }
        out[len] = b'/';
        out[len + 1..next].copy_from_slice(part);
        len = next;
    }
    Some(len)
}

/// The interpreters that are mapped onto [`SYSTEM_SHELL`].
const SHELL_INTERPRETERS: [&[u8]; 6] = [
    b"/bin/sh",
    b"/usr/bin/sh",
    b"/bin/bash",
    b"/usr/bin/bash",
    b"/bin/dash",
    b"/usr/bin/dash",
];

/// Splits a path into its parent directory and its file name.
///
/// The trailing slashes are dropped. The parent of a root entry is `/`, the
/// parent of a relative name is empty.
#[must_use]
pub fn split_path(path: &[u8]) -> Option<(&[u8], &[u8])> {
    let end = path.iter().rposition(|byte| *byte != b'/')?;
    let trimmed = &path[..=end];
    match trimmed.iter().rposition(|byte| *byte == b'/') {
        Some(0) => Some((&path[..1], &trimmed[1..])),
        Some(separator) => Some((&trimmed[..separator], &trimmed[separator + 1..])),
        None => Some((&[] as &[u8], trimmed)),
    }
}

/// The file name of a path.
#[must_use]
pub fn basename(path: &[u8]) -> Option<&[u8]> {
    split_path(path).map(|(_, name)| name)
}

/// Joins `directory` and `name` into `out` and returns the length.
///
/// Returns `None` when the result does not fit into `out`.
pub fn join_path(out: &mut [u8], directory: &[u8], name: &[u8]) -> Option<usize> {
    let needs_separator = !directory.is_empty() && !directory.ends_with(b"/");
    let length = directory
        .len()
        .checked_add(usize::from(needs_separator))?
        .checked_add(name.len())?;
    if length > out.len() {
        return None;
    }
    out[..directory.len()].copy_from_slice(directory);
    let mut position = directory.len();
    if needs_separator {
        out[position] = b'/';
        position += 1;
    }
    out[position..position + name.len()].copy_from_slice(name);
    Some(length)
}

/// The rewritten shell path, `None` when `path` is not a shell.
#[must_use]
pub fn rewrite_shell(path: &[u8]) -> Option<&'static [u8]> {
    if SHELL_INTERPRETERS.contains(&path) {
        Some(SYSTEM_SHELL)
    } else {
        None
    }
}

/// Rewrites a toolchain path onto the installed toolchain.
///
/// A path that does not exist but whose file name exists in `toolchain_bin`
/// is a leftover of another installation (or of a bare tool name that is
/// resolved absolutely): it is mapped onto the installed toolchain.
///
/// Returns the length of the rewritten path in `out`, `None` when the path
/// is kept.
pub fn rewrite_toolchain(
    path: &[u8],
    toolchain_bin: Option<&[u8]>,
    exists: impl Fn(&[u8]) -> bool,
    out: &mut [u8],
) -> Option<usize> {
    let toolchain_bin = toolchain_bin?;
    if toolchain_bin.is_empty() || exists(path) {
        return None;
    }
    let name = basename(path)?;
    if name.is_empty() {
        return None;
    }
    // The candidate must exist in the toolchain.
    let mut candidate = [0u8; MAX_PATH];
    let length = join_path(&mut candidate, toolchain_bin, name)?;
    if !exists(&candidate[..length]) {
        return None;
    }
    let length = join_path(out, toolchain_bin, name)?;
    Some(length)
}

/// A parsed shebang line.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Shebang<'a> {
    /// The interpreter that runs the script.
    pub interpreter: &'a [u8],
    /// The optional argument of the interpreter.
    pub argument: Option<&'a [u8]>,
}

/// Parses the shebang line of `content`.
///
/// `#!/usr/bin/env python3` reports `python3`, `#!/usr/bin/env -S node -u`
/// reports `node` with `-u` as its argument, `#!/bin/sh -e -u` reports the
/// shell with `-e -u` as its argument (the kernel passes the rest of the line
/// as one argument).
#[must_use]
pub fn parse_shebang(content: &[u8]) -> Option<Shebang<'_>> {
    let line = content.split(|byte| *byte == b'\n').next()?;
    let line = line.strip_suffix(b"\r").unwrap_or(line);
    let rest = line.strip_prefix(b"#!")?;
    let rest = trim_blanks(rest);
    if rest.is_empty() {
        return None;
    }

    let (interpreter, after) = split_first_token(rest);
    let after = trim_blanks(after);

    // `/usr/bin/env` runs the next token, its options are not part of the
    // command line of the interpreter.
    if basename(interpreter) == Some(b"env") {
        let mut tokens = after;
        loop {
            let (token, remaining) = split_first_token(tokens);
            if token.is_empty() {
                return None;
            }
            let remaining = trim_blanks(remaining);
            if token.starts_with(b"-") || token.contains(&b'=') {
                tokens = remaining;
                continue;
            }
            return Some(Shebang {
                interpreter: token,
                argument: non_empty(remaining),
            });
        }
    }

    Some(Shebang {
        interpreter,
        argument: non_empty(after),
    })
}

/// Splits the first blank separated token off [bytes].
fn split_first_token(bytes: &[u8]) -> (&[u8], &[u8]) {
    match bytes
        .iter()
        .position(|byte| *byte == b' ' || *byte == b'\t')
    {
        Some(index) => (&bytes[..index], &bytes[index..]),
        None => (bytes, &[]),
    }
}

/// [bytes] as an option, `None` when it is empty.
fn non_empty(bytes: &[u8]) -> Option<&[u8]> {
    (!bytes.is_empty()).then_some(bytes)
}

/// Skips the blanks between the shebang tokens.
///
/// Only spaces and tabs are skipped: that is what the kernel does after `#!`
/// (see `binfmt_script`), so a control character stays part of the
/// interpreter path and the shim interprets the line like the kernel.
fn trim_blanks(bytes: &[u8]) -> &[u8] {
    let start = bytes
        .iter()
        .position(|byte| *byte != b' ' && *byte != b'\t')
        .unwrap_or(bytes.len());
    &bytes[start..]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_split_path() {
        assert_eq!(split_path(b"/a/b/c.rs"), Some((&b"/a/b"[..], &b"c.rs"[..])));
        assert_eq!(split_path(b"/name"), Some((&b"/"[..], &b"name"[..])));
        assert_eq!(split_path(b"name"), Some((&b""[..], &b"name"[..])));
        assert_eq!(split_path(b"/a/b/"), Some((&b"/a"[..], &b"b"[..])));
        assert_eq!(split_path(b""), None);
        assert_eq!(split_path(b"///"), None);
    }

    #[test]
    fn test_basename() {
        assert_eq!(basename(b"/system/bin/sh"), Some(&b"sh"[..]));
        assert_eq!(basename(b"cargo"), Some(&b"cargo"[..]));
        assert_eq!(basename(b"/"), None);
    }

    #[test]
    fn test_join_path() {
        let mut out = [0u8; 64];
        let length = join_path(&mut out, b"/toolchain/bin", b"cargo").expect("it fits");
        assert_eq!(&out[..length], b"/toolchain/bin/cargo");

        let length = join_path(&mut out, b"/toolchain/bin/", b"rustc").expect("it fits");
        assert_eq!(&out[..length], b"/toolchain/bin/rustc");

        let length = join_path(&mut out, b"", b"cargo").expect("it fits");
        assert_eq!(&out[..length], b"cargo");

        let mut tiny = [0u8; 4];
        assert_eq!(join_path(&mut tiny, b"/toolchain", b"cargo"), None);
    }

    #[test]
    fn test_the_shells_are_mapped_onto_the_system_shell() {
        assert_eq!(rewrite_shell(b"/bin/sh"), Some(SYSTEM_SHELL));
        assert_eq!(rewrite_shell(b"/bin/bash"), Some(SYSTEM_SHELL));
        assert_eq!(rewrite_shell(b"/usr/bin/sh"), Some(SYSTEM_SHELL));
        assert_eq!(rewrite_shell(b"/system/bin/sh"), None);
        assert_eq!(rewrite_shell(b"/bin/ls"), None);
    }

    #[test]
    fn test_a_missing_toolchain_path_is_rewritten() {
        let toolchain = b"/app/files/toolchain/bin";
        let exists =
            |path: &[u8]| path == b"/app/files/toolchain/bin/cargo" || path == b"/still/here/cargo";
        let mut out = [0u8; MAX_PATH];

        // The old path is gone, the tool is in the toolchain.
        let length = rewrite_toolchain(
            b"/data/data/old/files/toolchain/bin/cargo",
            Some(toolchain),
            exists,
            &mut out,
        )
        .expect("it is rewritten");
        assert_eq!(
            &out[..length],
            toolchain
                .iter()
                .copied()
                .chain(*b"/cargo")
                .collect::<Vec<u8>>()
        );

        // The path exists: it is kept.
        assert_eq!(
            rewrite_toolchain(b"/still/here/cargo", Some(toolchain), exists, &mut out),
            None
        );

        // The tool is not in the toolchain: it is kept.
        assert_eq!(
            rewrite_toolchain(b"/old/bin/nope", Some(toolchain), exists, &mut out),
            None
        );

        // Without a toolchain nothing is rewritten.
        assert_eq!(
            rewrite_toolchain(b"/old/bin/cargo", None, exists, &mut out),
            None
        );
    }

    #[test]
    fn test_parse_shebang() {
        assert_eq!(
            parse_shebang(b"#!/bin/sh\n"),
            Some(Shebang {
                interpreter: b"/bin/sh",
                argument: None
            })
        );
        assert_eq!(
            parse_shebang(b"#! /bin/sh -e\n"),
            Some(Shebang {
                interpreter: b"/bin/sh",
                argument: Some(b"-e")
            })
        );
        assert_eq!(
            parse_shebang(b"#!/usr/bin/env python3\r\n"),
            Some(Shebang {
                interpreter: b"python3",
                argument: None
            })
        );
        assert_eq!(
            parse_shebang(b"#!/usr/bin/env -S node --enable\n"),
            Some(Shebang {
                interpreter: b"node",
                argument: Some(b"--enable")
            })
        );
        assert_eq!(
            parse_shebang(b"#!/usr/bin/env RUST_LOG=debug cargo\n"),
            Some(Shebang {
                interpreter: b"cargo",
                argument: None
            })
        );
        // The kernel skips only spaces and tabs after `#!`.
        assert_eq!(
            parse_shebang(b"#!\t/bin/sh\n"),
            Some(Shebang {
                interpreter: b"/bin/sh",
                argument: None
            })
        );
        assert_eq!(
            parse_shebang(b"#! \t /bin/sh\n"),
            Some(Shebang {
                interpreter: b"/bin/sh",
                argument: None
            })
        );
        // A control character is part of the interpreter path, like for the
        // kernel.
        assert_eq!(
            parse_shebang(b"#!\r/bin/sh\n"),
            Some(Shebang {
                interpreter: b"\r/bin/sh",
                argument: None
            })
        );
        assert_eq!(
            parse_shebang(b"#!\x0c/bin/sh\n"),
            Some(Shebang {
                interpreter: b"\x0c/bin/sh",
                argument: None
            })
        );
        assert_eq!(parse_shebang(b"#!/usr/bin/env\n"), None);
        assert_eq!(parse_shebang(b"#!\n"), None);
        assert_eq!(parse_shebang(b"not a shebang\n"), None);
        assert_eq!(parse_shebang(b""), None);
    }

    #[test]
    fn test_the_whole_shebang_argument_is_kept() {
        // The kernel passes the rest of the line as one argument.
        assert_eq!(
            parse_shebang(b"#!/bin/sh -e -u\n"),
            Some(Shebang {
                interpreter: b"/bin/sh",
                argument: Some(b"-e -u")
            })
        );
        assert_eq!(
            parse_shebang(b"#!/usr/bin/env -S node --a --b\n"),
            Some(Shebang {
                interpreter: b"node",
                argument: Some(b"--a --b")
            })
        );
    }

    #[test]
    fn test_a_script_with_a_crlf_shebang() {
        let content = b"#!/system/bin/sh\r\necho hi\r\n";

        assert_eq!(
            parse_shebang(content),
            Some(Shebang {
                interpreter: b"/system/bin/sh",
                argument: None
            })
        );
    }

    #[test]
    fn test_direct_exec_path_allows_only_clean_system_prefixes() {
        assert!(is_direct_exec_path(b"/system/bin/sh"));
        assert!(is_direct_exec_path(b"/system/bin/ls"));
        assert!(is_direct_exec_path(b"/system/bin/linker64"));
        assert!(is_direct_exec_path(b"/apex/com.android.runtime/bin/linker64"));
        assert!(is_direct_exec_path(b"/vendor/bin/toybox"));

        assert!(!is_direct_exec_path(
            b"/data/user/0/dev.masum.rustdroid/files/toolchain/bin/cargo"
        ));
        assert!(!is_direct_exec_path(b"/data/data/dev.masum.rustdroid/target/debug/hello"));
        assert!(!is_direct_exec_path(b"./cargo"));
        assert!(!is_direct_exec_path(b"/system/../data/local/tmp/bin"));
        assert!(!is_direct_exec_path(b"/system_other/bin/foo"));
    }

    #[test]
    fn test_is_elf64() {
        assert!(is_elf64(b"\x7fELF\x02\x01\x01\x00"));
        assert!(!is_elf64(b"\x7fELF\x01\x01\x01\x00"));
        assert!(!is_elf64(b"#!/system/bin/sh\n"));
        assert!(!is_elf64(b"\x7fELF"));
        assert!(!is_elf64(b""));
    }

    #[test]
    fn test_resolve_abs_path() {
        let mut out = [0u8; 128];

        let n = resolve_abs_path(&mut out, b"/data/app/hello", b"./target/debug/hello")
            .expect("it fits");
        assert_eq!(&out[..n], b"/data/app/hello/target/debug/hello");

        let n = resolve_abs_path(&mut out, b"/data/app/hello", b"../other/bin")
            .expect("it fits");
        assert_eq!(&out[..n], b"/data/app/other/bin");

        let n = resolve_abs_path(
            &mut out,
            b"/data/app/hello",
            b"/data/user/0/dev.masum.rustdroid/files/toolchain/bin/cargo",
        )
        .expect("it fits");
        assert_eq!(
            &out[..n],
            b"/data/user/0/dev.masum.rustdroid/files/toolchain/bin/cargo"
        );

        let n = resolve_abs_path(&mut out, b"/a/b", b"../../..").expect("it fits");
        assert_eq!(&out[..n], b"/");

        assert_eq!(resolve_abs_path(&mut out, b"relative", b"foo"), None);
    }
}
