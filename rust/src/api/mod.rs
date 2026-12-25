// The bridge API takes owned values: flutter_rust_bridge moves them across
// the Dart boundary and the wrappers hand them to the implementation.
#![expect(
    clippy::needless_pass_by_value,
    reason = "owned values are required by the flutter_rust_bridge API"
)]

pub mod background;
pub mod build;
pub mod editor;
pub mod git;
pub mod http_client;
pub mod lsp;
pub mod project;
pub mod runtime;
pub mod search;
pub mod settings;
pub mod simple;
pub mod terminal;
pub mod toolchain;
