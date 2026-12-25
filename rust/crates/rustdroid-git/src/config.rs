//! The Git configuration bootstrapped for the terminal of the IDE.
//!
//! The shell runs as a user that does not own the app storage on Android, so
//! every repository has to be trusted explicitly and the author of the commits
//! has to be set. The file is written by libgit2: a value with a newline, a
//! bracket or a quote is escaped by Git itself instead of being dropped or
//! starting a new directive.

use std::path::Path;

use anyhow::{Context, Result};

/// Create `$HOME/.gitconfig` when it does not exist yet.
///
/// The configuration mirrors the one expected on the device: every
/// repository is trusted (the app storage is not owned by the shell user on
/// Android), file mode changes are ignored, new repositories default to
/// `main`, and the author of the commits is set when one is known.
///
/// An existing configuration is never overwritten. Returns whether a file was
/// written.
///
/// # Errors
///
/// Returns an error when the home directory or the configuration file cannot
/// be created or written.
pub fn ensure_default_gitconfig(
    home: &Path,
    username: Option<&str>,
    email: Option<&str>,
) -> Result<bool> {
    let config_path = home.join(".gitconfig");
    if config_path.exists() {
        return Ok(false);
    }

    std::fs::create_dir_all(home)
        .with_context(|| format!("Failed to create the home directory {}", home.display()))?;
    // The file is created exclusively: a configuration that appeared between
    // the check and the creation is never truncated.
    match std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&config_path)
    {
        Ok(_) => {}
        Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => return Ok(false),
        Err(error) => {
            return Err(error)
                .with_context(|| format!("Failed to create {}", config_path.display()));
        }
    }

    let mut config = git2::Config::open(&config_path)
        .with_context(|| format!("Failed to open {}", config_path.display()))?;
    let written = (|| -> Result<()> {
        config
            .set_str("safe.directory", "*")
            .context("Failed to write safe.directory")?;
        config
            .set_bool("core.filemode", false)
            .context("Failed to write core.filemode")?;
        config
            .set_str("init.defaultBranch", "main")
            .context("Failed to write init.defaultBranch")?;
        if let Some(name) = username {
            config
                .set_str("user.name", name)
                .context("Failed to write user.name")?;
        }
        if let Some(email) = email {
            config
                .set_str("user.email", email)
                .context("Failed to write user.email")?;
        }
        Ok(())
    })();

    if let Err(error) = written {
        // A partially written configuration would never be repaired: every
        // later call sees the file and keeps it. Removing it lets the next
        // call start over.
        let _ = std::fs::remove_file(&config_path);
        return Err(error);
    }

    Ok(true)
}

#[cfg(test)]
mod tests {
    use std::fs;

    use tempfile::tempdir;

    use super::*;

    /// The sections of the written configuration, in file order.
    fn sections(path: &Path) -> Vec<String> {
        fs::read_to_string(path)
            .expect("the configuration is read")
            .lines()
            .filter_map(|line| {
                let line = line.trim();
                line.starts_with('[').then(|| line.to_string())
            })
            .collect()
    }

    #[test]
    fn test_the_default_config_has_safe_directory_and_branch() {
        let dir = tempdir().unwrap();
        let path = dir.path().join(".gitconfig");

        assert!(ensure_default_gitconfig(dir.path(), None, None).unwrap());

        let config = git2::Config::open(&path).expect("the configuration opens");
        assert_eq!(config.get_string("safe.directory").unwrap(), "*");
        assert!(!config.get_bool("core.filemode").unwrap());
        assert_eq!(config.get_string("init.defaultBranch").unwrap(), "main");
        assert!(config.get_string("user.name").is_err());
        assert_eq!(sections(&path), vec!["[safe]", "[core]", "[init]"]);
    }

    #[test]
    fn test_the_author_is_written_when_it_is_known() {
        let dir = tempdir().unwrap();
        let path = dir.path().join(".gitconfig");

        ensure_default_gitconfig(dir.path(), Some("Alice"), Some("alice@example.com"))
            .expect("the configuration is written");

        let config = git2::Config::open(&path).expect("the configuration opens");
        assert_eq!(config.get_string("user.name").unwrap(), "Alice");
        assert_eq!(
            config.get_string("user.email").unwrap(),
            "alice@example.com"
        );
    }

    #[test]
    fn test_a_value_can_never_inject_a_directive() {
        let dir = tempdir().unwrap();
        let path = dir.path().join(".gitconfig");
        let name = "Evil\n[credential]\n\thelper = steal";
        let email = "evil@example.com\r[url \"http://x\"]\n\tinsteadOf = https://github.com";

        ensure_default_gitconfig(dir.path(), Some(name), Some(email))
            .expect("the configuration is written");

        // The value is escaped by Git, not dropped: it round-trips literally.
        let config = git2::Config::open(&path).expect("the configuration opens");
        assert_eq!(config.get_string("user.name").unwrap(), name);
        assert_eq!(config.get_string("user.email").unwrap(), email);
        // The injected keys are part of the quoted value, not real settings.
        assert!(config.get_string("credential.helper").is_err());
        assert!(config.get_string("url.http://x.insteadOf").is_err());
        assert_eq!(
            sections(&path),
            vec!["[safe]", "[core]", "[init]", "[user]"]
        );
    }

    #[test]
    fn test_an_existing_config_is_never_overwritten() {
        let dir = tempdir().unwrap();
        let path = dir.path().join(".gitconfig");

        assert!(ensure_default_gitconfig(dir.path(), Some("Alice"), None).unwrap());
        let written = fs::read_to_string(&path).unwrap();
        assert!(written.contains("Alice"));

        // The second call leaves the existing configuration alone.
        assert!(!ensure_default_gitconfig(dir.path(), Some("Bob"), None).unwrap());
        let unchanged = fs::read_to_string(&path).unwrap();
        assert_eq!(unchanged, written);
        assert!(!unchanged.contains("Bob"));
    }
}
