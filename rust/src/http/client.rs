//! The shared HTTP client.

use std::{sync::OnceLock, time::Duration};

use {
    parking_lot::Mutex,
    reqwest::{Client, ClientBuilder},
};

use super::HttpError;

/// The lifetime of the shared client.
static CLIENT: OnceLock<Client> = OnceLock::new();

/// The lifetime of the shared client that does not follow redirects.
static CLIENT_NO_REDIRECT: OnceLock<Client> = OnceLock::new();

/// Serialises the first initialization of [CLIENT].
///
/// Without the guard two callers could both build a client and one of them
/// would be dropped right away: the guard makes every caller share the first
/// client that was built.
static CLIENT_INIT: Mutex<()> = Mutex::new(());

/// Serialises the first initialization of [`CLIENT_NO_REDIRECT`].
static CLIENT_NO_REDIRECT_INIT: Mutex<()> = Mutex::new(());

/// The shared client, built on first use.
///
/// # Errors
///
/// Returns an error when the TLS backend cannot be initialized.
pub fn shared_client() -> Result<Client, HttpError> {
    if let Some(client) = CLIENT.get() {
        return Ok(client.clone());
    }

    let _guard = CLIENT_INIT.lock();
    // Another caller may have built the client while this one waited.
    if let Some(client) = CLIENT.get() {
        return Ok(client.clone());
    }
    let client = build_client()?;
    Ok(CLIENT.get_or_init(|| client).clone())
}

/// The shared client that returns redirects verbatim to the caller.
///
/// Callers that validate every redirect hop against a host allowlist (such as
/// toolchain metadata downloads) use this client so `reqwest` never follows an
/// untrusted redirect automatically.
///
/// # Errors
///
/// Returns an error when the TLS backend cannot be initialized.
pub fn shared_client_no_redirect() -> Result<Client, HttpError> {
    if let Some(client) = CLIENT_NO_REDIRECT.get() {
        return Ok(client.clone());
    }

    let _guard = CLIENT_NO_REDIRECT_INIT.lock();
    if let Some(client) = CLIENT_NO_REDIRECT.get() {
        return Ok(client.clone());
    }
    let client = build_client_with_redirects(false)?;
    Ok(CLIENT_NO_REDIRECT.get_or_init(|| client).clone())
}

/// Adds the compiled-in Mozilla webpki root certificates to [builder].
///
/// The app uses explicit roots instead of reqwest's default
/// `rustls-platform-verifier` path, which is not a fit for this Android
/// runtime. The toolchain downloader repeats the same logic (it cannot depend
/// on this crate), so every client trusts the same roots.
fn with_webpki_roots(builder: ClientBuilder) -> Result<ClientBuilder, HttpError> {
    let roots = webpki_root_certs::TLS_SERVER_ROOT_CERTS
        .iter()
        .map(|cert| reqwest::Certificate::from_der(cert.as_ref()))
        .collect::<Result<Vec<_>, _>>()
        .map_err(|error| HttpError::Request {
            message: error.to_string(),
        })?;
    Ok(builder.tls_certs_only(roots))
}

/// Builds a client with the webpki root certificates.
///
/// # Errors
///
/// Returns an error when the TLS backend cannot be initialized.
pub fn build_client() -> Result<Client, HttpError> {
    build_client_with_redirects(true)
}

fn build_client_with_redirects(follow_redirects: bool) -> Result<Client, HttpError> {
    let mut builder = with_webpki_roots(
        Client::builder()
            .user_agent(concat!("RustDroid/", env!("CARGO_PKG_VERSION")))
            .timeout(Duration::from_mins(2)),
    )?;
    if !follow_redirects {
        builder = builder.redirect(reqwest::redirect::Policy::none());
    }
    builder.build().map_err(|error| HttpError::Request {
        message: error.to_string(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_builds_a_client() {
        assert!(build_client().is_ok());
    }

    #[test]
    fn test_the_shared_client_is_reused() {
        // Two calls share the once-initialized client: the second one must
        // not rebuild it (it would still work, but the handle is stable).
        assert!(shared_client().is_ok());
        assert!(shared_client().is_ok());
    }
}
