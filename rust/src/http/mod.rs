//! The HTTP stack of the app.
//!
//! One `reqwest` client (rustls, the CA bundle of the app) is shared by every
//! feature of the core: the GitHub API and the REST tester. The toolchain
//! crate builds its own download client (it cannot depend on the core).

pub mod client;
pub mod rest;

pub use {client::*, rest::*};

use thiserror::Error;

/// Errors of the HTTP stack.
#[derive(Debug, Error)]
pub enum HttpError {
    /// The URL is invalid.
    #[error("The URL {url} is invalid: {message}")]
    InvalidUrl {
        /// The requested URL.
        url: String,
        /// The reason of the failure.
        message: String,
    },
    /// The HTTP method is not supported.
    #[error("The HTTP method {method} is not supported")]
    InvalidMethod {
        /// The requested method.
        method: String,
    },
    /// A header is invalid.
    #[error("The header {name} is invalid")]
    InvalidHeader {
        /// The name of the header.
        name: String,
    },
    /// The request failed.
    #[error("The request failed: {message}")]
    Request {
        /// The reason of the failure.
        message: String,
    },
}
