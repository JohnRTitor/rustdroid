//! Security helpers for remote credentials, transport validation, and safe path checks.

use std::path::{Component, Path};

use {
    anyhow::{Result, anyhow, bail},
    git2::{Cred, CredentialType, FetchOptions, RemoteCallbacks, Repository},
};

/// The only host a personal access token is ever sent to.
pub(crate) const CREDENTIAL_HOST: &str = "github.com";

/// Build the credential callbacks used for remote operations.
///
/// A personal access token is used as the password when one is provided.
pub(crate) fn credential_callbacks(
    username: Option<&str>,
    pat: Option<&str>,
) -> RemoteCallbacks<'static> {
    let mut callbacks = RemoteCallbacks::new();

    match pat {
        Some(token) if !token.is_empty() => {
            let user = username.unwrap_or("git").to_string();
            let password = token.to_string();
            callbacks.credentials(move |url, _username_from_url, allowed_types| {
                credential_for_url(url, &user, &password, allowed_types)
            });
        }
        _ => {
            callbacks.credentials(|_url, _username_from_url, _allowed_types| Cred::default());
        }
    }

    callbacks
}

/// The credential that is offered for a remote.
///
/// The personal access token is only offered for `https://github.com`: every
/// other host receives no credential at all. A repository can rewrite its
/// remotes with a `url.<base>.insteadOf` rule, so the host of the URL that is
/// actually contacted is the one that decides whether the token may be sent.
pub(crate) fn credential_for_url(
    url: &str,
    user: &str,
    password: &str,
    allowed_types: CredentialType,
) -> Result<Cred, git2::Error> {
    if !allowed_types.contains(CredentialType::USER_PASS_PLAINTEXT) {
        return Cred::default();
    }
    if !is_github_https_url(url) {
        return Cred::default();
    }

    Cred::userpass_plaintext(user, password)
}

/// The fetch options of a remote operation.
pub(crate) fn fetch_options(callbacks: RemoteCallbacks<'static>) -> FetchOptions<'static> {
    let mut options = FetchOptions::new();
    options.remote_callbacks(callbacks);
    options
}

/// Whether the URL points at the GitHub host over HTTPS.
///
/// Two parsers decide what the URL means: the `url` crate (the WHATWG rules an
/// HTTP client follows) and the parser of libgit2, which connects to the
/// remote. Both have to name `github.com` - libgit2 ends the authority only at
/// `/` and splits the user information at the last `@`, so
/// `https://github.com\@evil.example/` connects to `evil.example` while the
/// WHATWG parser reports `github.com`.
pub(crate) fn is_github_https_url(raw: &str) -> bool {
    let Ok(parsed) = url::Url::parse(raw) else {
        return false;
    };
    if parsed.scheme() != "https"
        || !parsed
            .host_str()
            .is_some_and(|host| host.eq_ignore_ascii_case(CREDENTIAL_HOST))
        || parsed.port_or_known_default() != Some(443)
    {
        return false;
    }

    let Some((_scheme, rest)) = raw.split_once("://") else {
        return false;
    };
    let authority = rest.split('/').next().unwrap_or_default();
    let host_port = authority
        .rsplit_once('@')
        .map_or(authority, |(_user, host_port)| host_port);

    host_port.eq_ignore_ascii_case(CREDENTIAL_HOST)
        || host_port.eq_ignore_ascii_case("github.com:443")
}

/// The scheme of a URL, e.g. `https` for `https://github.com/owner/repo`.
///
/// A local path (`/data/user/0/…/remote.git`) has no scheme.
pub(crate) fn url_scheme(url: &str) -> Option<String> {
    url::Url::parse(url)
        .ok()
        .map(|parsed| parsed.scheme().to_string())
}

/// Ensure that a remote can be contacted without leaking a credential.
///
/// Only HTTPS remotes and local paths are allowed: every other transport
/// (`ssh://`, `git://`, `http://`, …) would either send the data in clear or
/// would fail in an unclear way. A push uses the push URL when one is
/// configured, so it is checked as well.
pub(crate) fn ensure_secure_remote(
    repo: &Repository,
    remote_name: &str,
    remote: &git2::Remote<'_>,
) -> Result<()> {
    let fetch_url = remote.url().unwrap_or_default();
    ensure_secure_url(
        remote_name,
        &effective_remote_url(repo, fetch_url, Rewrite::Fetch),
    )?;

    if let Ok(Some(push_url)) = remote.pushurl()
        && !push_url.trim().is_empty()
    {
        ensure_secure_url(
            remote_name,
            &effective_remote_url(repo, push_url, Rewrite::Push),
        )?;
    }

    Ok(())
}

/// Refuse a remote URL that is not HTTPS or a local path.
pub(crate) fn ensure_secure_url(remote_name: &str, effective_url: &str) -> Result<()> {
    match url_scheme(effective_url) {
        None => Ok(()),
        Some(scheme) if scheme == "https" || scheme == "file" => Ok(()),
        Some(scheme) => bail!(
            "Remote '{remote_name}' uses the '{scheme}' transport: only https:// remotes are supported"
        ),
    }
}

/// The kind of URL rewriting that applies to a remote URL.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Rewrite {
    /// The fetch URL: `url.<base>.insteadOf`.
    Fetch,
    /// The push URL: `url.<base>.pushInsteadOf`.
    Push,
}

impl Rewrite {
    /// The configuration variable (in lowercase) of the rewrite.
    fn variable(self) -> &'static str {
        match self {
            Self::Fetch => "insteadof",
            Self::Push => "pushinsteadof",
        }
    }
}

/// The URL the remote is contacted with, after the `url.<base>.insteadOf`
/// (or `pushInsteadOf`) rules of the repository were applied.
pub(crate) fn effective_remote_url(repo: &Repository, remote_url: &str, rewrite: Rewrite) -> String {
    let variable = rewrite.variable();
    let Ok(config) = repo.config() else {
        return remote_url.to_string();
    };
    let Ok(mut entries) = config.entries(Some(&format!("url.*.{variable}"))) else {
        return remote_url.to_string();
    };

    let mut best: Option<(String, String)> = None;
    while let Some(entry) = entries.next() {
        let Ok(entry) = entry else {
            continue;
        };

        let name = entry.name().unwrap_or_default().to_string();
        let prefix = entry.value().unwrap_or_default().to_string();

        let Some(base) = rewrite_base(&name, variable) else {
            continue;
        };
        if prefix.is_empty() || !remote_url.starts_with(&prefix) {
            continue;
        }
        if best
            .as_ref()
            .is_none_or(|(best_prefix, _)| prefix.len() > best_prefix.len())
        {
            best = Some((prefix, base));
        }
    }

    match best {
        Some((prefix, base)) => format!("{}{}", base, &remote_url[prefix.len()..]),
        None => remote_url.to_string(),
    }
}

/// The base URL of a `url.<base>.<variable>` configuration key.
fn rewrite_base(key: &str, variable: &str) -> Option<String> {
    let lower = key.to_ascii_lowercase();
    let rest = lower.strip_prefix("url.")?;
    let (_, name) = rest.rsplit_once('.')?;
    if name != variable {
        return None;
    }

    let base = &key["url.".len()..key.len() - name.len() - 1];
    (!base.is_empty()).then(|| base.to_string())
}

/// Validates a plain relative repository path (no traversal, no absolute prefix,
/// no backslashes/newlines/NUL). Strips trailing slashes so directory entries
/// like `newdir/` normalize cleanly.
///
/// Exact index APIs (`index.add_path`, `index.remove_path`) do not interpret
/// pathspec globs, so brackets or `*` inside filenames are allowed here.
pub(crate) fn validate_plain_relative_path(raw: &str) -> Result<String> {
    let trimmed = raw.trim_end_matches('/');
    if trimmed.is_empty()
        || trimmed.contains(['\\', '\n', '\r', '\0'])
        || Path::new(trimmed).is_absolute()
    {
        return Err(anyhow!("Invalid repository path: {raw:?}"));
    }
    let plain = Path::new(trimmed)
        .components()
        .all(|component| matches!(component, Component::Normal(_)));
    if !plain {
        return Err(anyhow!("Invalid repository path: {raw:?}"));
    }
    if trimmed == ".git" || trimmed.starts_with(".git/") {
        return Err(anyhow!("Refusing to operate on .git metadata: {raw:?}"));
    }
    Ok(trimmed.to_string())
}

/// Validates a relative path that will be passed to a pathspec-matching API.
pub(crate) fn validate_pathspec_safe_path(raw: &str) -> Result<String> {
    let clean = validate_plain_relative_path(raw)?;
    if clean.contains(['*', '?', '[', ']']) || clean.starts_with('!') {
        return Err(anyhow!("The path {raw:?} cannot be used with a pathspec"));
    }
    Ok(clean)
}

#[cfg(test)]
mod tests {
    use {super::*, tempfile::tempdir};

    const PLAINTEXT: CredentialType = CredentialType::USER_PASS_PLAINTEXT;

    #[test]
    fn test_the_credential_is_offered_to_github_over_https() {
        let credential = credential_for_url(
            "https://github.com/owner/repo.git",
            "git",
            "ghp_secret",
            PLAINTEXT,
        )
        .expect("the credential should be created");

        assert!(credential.has_username());
    }

    #[test]
    fn test_the_credential_is_not_offered_to_another_host() {
        let credential =
            credential_for_url("https://evil.example/", "git", "ghp_secret", PLAINTEXT)
                .expect("the credential should be created");

        assert!(
            !credential.has_username(),
            "no credential may be offered to a host that is not github.com"
        );
    }

    #[test]
    fn test_the_credential_is_not_offered_to_github_over_another_transport() {
        for url in [
            "http://github.com/owner/repo.git",
            "ssh://git@github.com/owner/repo.git",
            "https://github.com.evil.example/owner/repo.git",
            "https://notgithub.com/owner/repo.git",
            "https://github.com:8443/owner/repo.git",
        ] {
            let credential = credential_for_url(url, "git", "ghp_secret", PLAINTEXT)
                .expect("the credential should be created");
            assert!(
                !credential.has_username(),
                "no credential may be offered for {url}"
            );
        }
    }

    #[test]
    fn test_the_credential_is_not_offered_to_a_host_hidden_behind_github() {
        for url in [
            "https://github.com\\@evil.example/owner/repo.git",
            "https://github.com%5C@evil.example/owner/repo.git",
            "https://github.com%2F@evil.example/owner/repo.git",
            "https://github.com#@evil.example/owner/repo.git",
            "https://github.com?@evil.example/owner/repo.git",
        ] {
            let credential = credential_for_url(url, "git", "ghp_secret", PLAINTEXT)
                .expect("the credential should be created");
            assert!(
                !credential.has_username(),
                "no credential may be offered for {url}"
            );
        }
    }

    #[test]
    fn test_the_credential_is_offered_to_github_with_its_port() {
        for url in [
            "https://github.com/owner/repo.git",
            "https://GitHub.com/owner/repo.git",
            "https://github.com:443/owner/repo.git",
            "https://git@github.com/owner/repo.git",
        ] {
            let credential = credential_for_url(url, "git", "ghp_secret", PLAINTEXT)
                .expect("the credential should be created");
            assert!(
                credential.has_username(),
                "the credential is missing for {url}"
            );
        }
    }

    #[test]
    fn test_a_remote_without_a_scheme_is_a_local_path() {
        assert_eq!(url_scheme("/data/user/0/app/files/remote.git"), None);
        assert_eq!(
            url_scheme("https://github.com/owner/repo.git").as_deref(),
            Some("https")
        );
        assert_eq!(
            url_scheme("ssh://git@github.com/owner/repo.git").as_deref(),
            Some("ssh")
        );
    }

    #[test]
    fn test_the_credential_host_is_parsed_like_a_url_client() {
        assert!(is_github_https_url("https://github.com/owner/repo.git"));
        assert!(is_github_https_url("https://github.com:443/owner/repo.git"));
        assert!(is_github_https_url("https://git@github.com/owner/repo.git"));
        assert!(!is_github_https_url("https://github.com./owner/repo.git"));
        assert!(!is_github_https_url(
            "https://github.com%2Eevil.example/owner/repo.git"
        ));
        assert!(!is_github_https_url(
            "https://evil.example\\@github.com/owner/repo.git"
        ));
        assert!(!is_github_https_url("https://[::1]/owner/repo.git"));
        assert!(!is_github_https_url(
            "https://github.com:8443/owner/repo.git"
        ));
    }

    #[test]
    fn test_effective_remote_url_rewrites() {
        let dir = tempdir().unwrap();
        let repo = Repository::init(dir.path()).unwrap();
        let mut config = repo.config().unwrap();
        config
            .set_str(
                "url.https://first.example/.insteadOf",
                "https://github.com/",
            )
            .unwrap();
        config
            .set_str(
                "url.https://second.example/.insteadOf",
                "https://github.com/owner/",
            )
            .unwrap();
        config
            .set_str("url.https://case.example/.InsteadOf", "https://gitlab.com/")
            .unwrap();
        config
            .set_str(
                "url.https://mirror.example/.pushInsteadOf",
                "https://github.com/",
            )
            .unwrap();
        drop(config);

        let repo = Repository::open(dir.path()).unwrap();
        assert_eq!(
            effective_remote_url(&repo, "https://github.com/owner/repo.git", Rewrite::Fetch),
            "https://second.example/repo.git"
        );
        assert_eq!(
            effective_remote_url(&repo, "https://gitlab.com/owner/repo.git", Rewrite::Fetch),
            "https://case.example/owner/repo.git"
        );
        assert_eq!(
            effective_remote_url(&repo, "https://github.com/owner/repo.git", Rewrite::Push),
            "https://mirror.example/owner/repo.git"
        );
    }

    #[test]
    fn test_path_validation() {
        assert_eq!(
            validate_plain_relative_path("src/main.rs").unwrap(),
            "src/main.rs"
        );
        assert_eq!(validate_plain_relative_path("newdir/").unwrap(), "newdir");
        assert_eq!(
            validate_plain_relative_path("routes/[id].rs").unwrap(),
            "routes/[id].rs"
        );
        for bad in [
            "",
            "/",
            "/etc/passwd",
            "../secret",
            "a/../../b",
            "a\\b",
            "a\nb",
            ".git",
            ".git/config",
        ] {
            assert!(
                validate_plain_relative_path(bad).is_err(),
                "{bad:?} should be rejected"
            );
        }
        assert!(validate_pathspec_safe_path("*").is_err());
        assert!(validate_pathspec_safe_path("!tracked.txt").is_err());
        assert!(validate_pathspec_safe_path("[t]racked.txt").is_err());
        assert!(validate_pathspec_safe_path("src/main.rs").is_ok());
    }
}
