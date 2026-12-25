//! The REST request runner of the REST API tester.

use {
    reqwest::{
        Method,
        header::{HeaderName, HeaderValue},
    },
    serde::{Deserialize, Serialize},
    std::time::Instant,
};

use super::{HttpError, shared_client};

/// A header of a request or a response.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HttpHeader {
    /// The name of the header.
    pub name: String,
    /// The value of the header.
    pub value: String,
}

/// An HTTP method supported by the REST tester.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum HttpMethod {
    Get,
    Post,
    Put,
    Patch,
    Delete,
    Head,
    Options,
}

impl HttpMethod {
    /// The method as it appears on the wire.
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Get => "GET",
            Self::Post => "POST",
            Self::Put => "PUT",
            Self::Patch => "PATCH",
            Self::Delete => "DELETE",
            Self::Head => "HEAD",
            Self::Options => "OPTIONS",
        }
    }

    /// The `reqwest` method of [self].
    #[must_use]
    pub const fn reqwest_method(self) -> Method {
        match self {
            Self::Get => Method::GET,
            Self::Post => Method::POST,
            Self::Put => Method::PUT,
            Self::Patch => Method::PATCH,
            Self::Delete => Method::DELETE,
            Self::Head => Method::HEAD,
            Self::Options => Method::OPTIONS,
        }
    }
}

/// A request of the REST tester.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HttpRequestSpec {
    /// The HTTP method of the request.
    pub method: HttpMethod,
    /// The URL of the request.
    pub url: String,
    /// The headers of the request.
    pub headers: Vec<HttpHeader>,
    /// The body of the request.
    pub body: Option<String>,
}

/// The response of a REST request.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HttpResponseData {
    /// The numeric status code.
    pub status: u16,
    /// The reason phrase of the status.
    pub status_text: String,
    /// The headers of the response.
    pub headers: Vec<HttpHeader>,
    /// The body of the response, truncated to [`MAX_RESPONSE_BODY`] bytes.
    pub body: String,
    /// The number of body bytes the server sent (not the kept ones).
    pub body_size: u64,
    /// Whether the body was truncated because it is larger than
    /// [`MAX_RESPONSE_BODY`].
    pub truncated: bool,
    /// The time from the start of the request until the body was read, in
    /// milliseconds.
    pub elapsed_ms: u64,
}

/// The largest response body the tester keeps (8 MiB).
///
/// A response is shown in the UI: a bigger body is truncated instead of
/// filling the memory of the device.
pub const MAX_RESPONSE_BODY: usize = 8 * 1024 * 1024;

/// Runs `spec` and reports the response with its timing.
///
/// # Errors
///
/// Returns an error when the method, the URL or a header is invalid, or when
/// the request fails.
pub async fn execute(spec: HttpRequestSpec) -> Result<HttpResponseData, HttpError> {
    let client = shared_client()?;

    let mut builder = client.request(spec.method.reqwest_method(), &spec.url);
    for header in &spec.headers {
        let name = HeaderName::from_bytes(header.name.trim().as_bytes()).map_err(|_| {
            HttpError::InvalidHeader {
                name: header.name.clone(),
            }
        })?;
        let value =
            HeaderValue::from_str(header.value.trim()).map_err(|_| HttpError::InvalidHeader {
                name: header.name.clone(),
            })?;
        builder = builder.header(name, value);
    }
    if let Some(body) = spec.body {
        builder = builder.body(body);
    }

    let started = Instant::now();
    let mut response = builder.send().await.map_err(|error| HttpError::Request {
        message: error.to_string(),
    })?;

    let status = response.status();
    let headers = response
        .headers()
        .iter()
        .map(|(name, value)| HttpHeader {
            name: name.to_string(),
            value: value.to_str().unwrap_or_default().to_string(),
        })
        .collect();

    let mut body_bytes = Vec::new();
    let mut received = 0u64;
    while let Some(chunk) = response.chunk().await.map_err(|error| HttpError::Request {
        message: error.to_string(),
    })? {
        received += chunk.len() as u64;
        let remaining = MAX_RESPONSE_BODY.saturating_sub(body_bytes.len());
        if remaining == 0 {
            // The rest is drained (and counted) without being kept.
            continue;
        }
        let take = remaining.min(chunk.len());
        body_bytes.extend_from_slice(&chunk[..take]);
    }
    // The duration covers the whole exchange, not only the first byte.
    let elapsed_ms = u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX);

    Ok(HttpResponseData {
        status: status.as_u16(),
        status_text: status.canonical_reason().unwrap_or_default().to_string(),
        headers,
        body_size: received,
        truncated: received > body_bytes.len() as u64,
        body: String::from_utf8_lossy(&body_bytes).into_owned(),
        elapsed_ms,
    })
}

#[cfg(test)]
mod tests {
    use {
        super::*,
        std::{
            io::{Read, Write},
            net::TcpListener,
            thread,
        },
    };

    /// Starts a one-shot HTTP server, returns its URL and the request it got.
    fn one_shot_server(response: &'static str) -> (String, thread::JoinHandle<String>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("a free port");
        let address = listener.local_addr().expect("the address");
        let handle = thread::spawn(move || {
            let (mut stream, _) = listener.accept().expect("a connection");
            let mut buffer = [0u8; 8192];
            let read = stream.read(&mut buffer).expect("the request");
            let request = String::from_utf8_lossy(&buffer[..read]).into_owned();
            stream.write_all(response.as_bytes()).expect("the response");
            request
        });
        (format!("http://{address}/api"), handle)
    }

    fn runtime() -> tokio::runtime::Runtime {
        tokio::runtime::Runtime::new().expect("a runtime")
    }

    #[test]
    fn test_executes_a_request_and_reports_the_response() {
        let (url, server) = one_shot_server(
            "HTTP/1.1 201 Created\r\nContent-Type: text/plain\r\nContent-Length: 5\r\n\r\nhello",
        );

        let response = runtime()
            .block_on(execute(HttpRequestSpec {
                method: HttpMethod::Post,
                url: url.clone(),
                headers: vec![HttpHeader {
                    name: "X-Test".to_string(),
                    value: "yes".to_string(),
                }],
                body: Some("ping".to_string()),
            }))
            .expect("the response");

        let request = server.join().expect("the server");
        assert!(request.starts_with("POST /api HTTP/1.1"));
        assert!(request.to_lowercase().contains("x-test: yes"));
        assert!(request.ends_with("ping"));

        assert_eq!(response.status, 201);
        assert_eq!(response.status_text, "Created");
        assert_eq!(response.body, "hello");
        assert_eq!(response.body_size, 5);
        assert!(!response.truncated);
        assert!(response.headers.iter().any(|header| {
            header.name.eq_ignore_ascii_case("content-type") && header.value == "text/plain"
        }));
    }

    #[test]
    fn test_every_method_has_its_wire_spelling() {
        for (method, name) in [
            (HttpMethod::Get, "GET"),
            (HttpMethod::Post, "POST"),
            (HttpMethod::Put, "PUT"),
            (HttpMethod::Patch, "PATCH"),
            (HttpMethod::Delete, "DELETE"),
            (HttpMethod::Head, "HEAD"),
            (HttpMethod::Options, "OPTIONS"),
        ] {
            assert_eq!(method.as_str(), name);
            assert_eq!(method.reqwest_method().as_str(), name);
        }
    }

    #[test]
    fn test_rejects_an_invalid_url() {
        let result = runtime().block_on(execute(HttpRequestSpec {
            method: HttpMethod::Get,
            url: "not a url".to_string(),
            headers: vec![],
            body: None,
        }));

        assert!(matches!(result, Err(HttpError::Request { .. })));
    }

    #[test]
    fn test_rejects_an_invalid_header() {
        let result = runtime().block_on(execute(HttpRequestSpec {
            method: HttpMethod::Get,
            url: "http://127.0.0.1/".to_string(),
            headers: vec![HttpHeader {
                name: "bad header".to_string(),
                value: "x".to_string(),
            }],
            body: None,
        }));

        assert!(matches!(result, Err(HttpError::InvalidHeader { .. })));
    }

    #[test]
    fn test_a_connection_error_is_reported() {
        // Port 1 is never open: the connection is refused immediately.
        let result = runtime().block_on(execute(HttpRequestSpec {
            method: HttpMethod::Get,
            url: "http://127.0.0.1:1/".to_string(),
            headers: vec![],
            body: None,
        }));

        assert!(matches!(result, Err(HttpError::Request { .. })));
    }
}
