use anyhow::Result;

pub use crate::http::rest::{HttpHeader, HttpRequestSpec, HttpResponseData};

/// Runs a REST request and reports the response with its status, headers,
/// body and timing.
///
/// The shared client of the app is used, so the request reuses its TLS
/// configuration and its connection pool.
///
/// # Errors
///
/// Returns an error when the request cannot be built, sent or read.
pub async fn execute_http_request(request: HttpRequestSpec) -> Result<HttpResponseData> {
    Ok(crate::http::rest::execute(request).await?)
}
