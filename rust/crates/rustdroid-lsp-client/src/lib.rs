//! Asynchronous Language Server Protocol client for `rust-analyzer`.
//!
//! Owns the hardened `Content-Length` framing codec, unified pending-request
//! registry with RAII `$/cancelRequest` cleanup, dual-layer pushed/pulled
//! diagnostics hub, and protocol model conversions. App-level global singleton
//! state and Android build hooks live in `rustdroid_core`.

pub mod client;
pub mod diagnostics;
pub mod models;
pub mod transport;

pub use client::{LspClient, LspLaunchHooks, detect_rust_analyzer_binary};

#[cfg(test)]
mod tests {
    use {
        super::*,
        crate::models::LspServerStatus,
        rustdroid_runtime::{
            paths::{toolchain_bin_dirs, toolchain_lib_dirs},
            test_support::{EnvGuard, ensure_paths, lock_env},
        },
        std::collections::HashMap,
    };

    /// The environment of [command] as a map of strings.
    fn command_env(command: &tokio::process::Command) -> HashMap<String, String> {
        command
            .as_std()
            .get_envs()
            .filter_map(|(key, value)| {
                let key = key.to_string_lossy().to_string();
                let value = value.map(|value| value.to_string_lossy().to_string())?;
                Some((key, value))
            })
            .collect()
    }

    #[tokio::test]
    async fn test_lsp_client_lifecycle_and_completions() {
        let client = LspClient::new("/workspace".to_string());
        assert_eq!(client.status(), LspServerStatus::Stopped);

        assert!(
            client
                .did_open("/workspace/src/main.rs", "fn main() {}")
                .await
                .is_ok()
        );
        assert!(
            client
                .did_change("/workspace/src/main.rs", "fn main() { println!(); }")
                .await
                .is_ok()
        );

        let completions = client
            .request_completions("/workspace/src/main.rs", 1, 5)
            .await
            .expect("the request is bounded");
        assert!(completions.is_empty());

        assert!(client.did_close("/workspace/src/main.rs").await.is_ok());
        assert!(client.stop().await.is_ok());
    }

    #[tokio::test]
    async fn test_start_without_rust_analyzer_reports_a_crash() {
        let (client, result) = {
            let _env_guard = EnvGuard::set("PATH", "/definitely/not/here");
            let client = LspClient::new("/workspace".to_string());
            let result = client.start().await;
            (client, result)
        };

        assert!(result.is_err(), "a missing rust-analyzer is an error");
        assert_eq!(client.status(), LspServerStatus::Crashed);
    }

    #[test]
    fn test_rust_analyzer_command_carries_the_toolchain_environment() {
        let _env_guard = lock_env();
        ensure_paths();
        let bin = format!(
            "{}/rust-analyzer",
            toolchain_bin_dirs()
                .first()
                .map_or("toolchain/bin", String::as_str)
        );
        let command = client::rust_analyzer_command(&bin, Some("/workspace"), None);
        let env = command_env(&command);

        let path = env
            .get("PATH")
            .expect("The language server must be started with an explicit PATH");
        for bin_dir in toolchain_bin_dirs() {
            assert!(
                path.split(':').any(|entry| entry == bin_dir),
                "PATH must contain the toolchain bin directory {bin_dir}: {path}"
            );
        }

        let ld_library_path = env
            .get("LD_LIBRARY_PATH")
            .expect("The language server must be started with an explicit LD_LIBRARY_PATH");
        for lib_dir in toolchain_lib_dirs() {
            assert!(
                ld_library_path.split(':').any(|entry| entry == lib_dir),
                "LD_LIBRARY_PATH must contain the toolchain lib directory {lib_dir}: {ld_library_path}"
            );
        }
    }

    #[tokio::test]
    #[ignore = "requires rust-analyzer on PATH"]
    #[expect(
        clippy::too_many_lines,
        reason = "exercises the full live rust-analyzer LSP lifecycle in one smoke test"
    )]
    async fn test_live_rust_analyzer_diagnostics_formatting_and_completions() {
        let dir = tempfile::tempdir().expect("tempdir");
        let src = dir.path().join("src");
        std::fs::create_dir_all(&src).expect("src dir");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"lsp_smoke\"\nversion = \"0.1.0\"\nedition = \"2021\"\n",
        )
        .expect("Cargo.toml");
        let main_rs = src.join("main.rs");
        let main_path = main_rs.to_string_lossy().into_owned();
        let initial = "fn main() {\n    let x = 1;\n    println!(\"{x}\");\n}\n";
        std::fs::write(&main_rs, initial).expect("main.rs");

        let client = LspClient::new(dir.path().to_string_lossy().into_owned());
        client.start().await.expect("rust-analyzer should start");
        assert_eq!(client.status(), LspServerStatus::Ready);

        let (_sub_id, mut updates) = client
            .subscribe_diagnostics()
            .expect("diagnostics stream open");

        client.did_open(&main_path, initial).await.expect("didOpen");

        let missing_semi = "fn main() {\n    let x = 1\n    println!(\"{x}\");\n}\n";
        client
            .did_change(&main_path, missing_semi)
            .await
            .expect("didChange missing semi");

        let mut saw_semi_error = false;
        let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(12);
        while tokio::time::Instant::now() < deadline {
            let _ = client.request_diagnostics(&main_path).await;
            match tokio::time::timeout(std::time::Duration::from_millis(500), updates.recv()).await {
                Ok(Some(update))
                    if update.file_path == main_path
                        && update
                            .diagnostics
                            .iter()
                            .any(|d| d.message.contains("SEMICOLON")) =>
                {
                    saw_semi_error = true;
                    break;
                }
                _ => tokio::time::sleep(std::time::Duration::from_millis(250)).await,
            }
        }
        assert!(
            saw_semi_error,
            "expected SEMICOLON diagnostic from rust-analyzer"
        );

        let unformatted = "fn main(){let x=1;println!(\"{x}\");}\n";
        client
            .did_change(&main_path, unformatted)
            .await
            .expect("didChange unformatted");
        let formatted = client
            .request_formatting(&main_path)
            .await
            .expect("formatting unformatted");
        assert_eq!(formatted, initial, "expected rustfmt output");

        client
            .did_change(&main_path, &formatted)
            .await
            .expect("didChange formatted");
        let unchanged = client
            .request_formatting(&main_path)
            .await
            .expect("formatting already formatted");
        assert_eq!(unchanged, formatted);

        let with_prefix = "fn main() {\n    pr\n}\n";
        client
            .did_change(&main_path, with_prefix)
            .await
            .expect("didChange prefix");
        let completions = client
            .request_completions(&main_path, 2, 7)
            .await
            .expect("completions");
        let println_item = completions
            .iter()
            .find(|c| c.label.starts_with("println!"))
            .expect("expected println! completion");
        if let Some(insert) = &println_item.insert_text {
            assert!(
                !insert.contains("$0"),
                "snippet placeholder leaked: {insert}"
            );
        }

        let bad_macro = "fn main() {\n    prfintln!(\"nope\");\n}\n";
        client
            .did_change(&main_path, bad_macro)
            .await
            .expect("didChange bad macro");
        let mut saw_macro_err = false;
        let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(10);
        while tokio::time::Instant::now() < deadline {
            let _ = client.request_diagnostics(&main_path).await;
            match tokio::time::timeout(std::time::Duration::from_secs(2), updates.recv()).await {
                Ok(Some(update))
                    if update.file_path == main_path
                        && update
                            .diagnostics
                            .iter()
                            .any(|d| d.message.contains("prfintln")) =>
                {
                    saw_macro_err = true;
                    break;
                }
                _ => tokio::time::sleep(std::time::Duration::from_millis(250)).await,
            }
        }
        assert!(saw_macro_err, "expected live unsaved prfintln! diagnostic");

        let sample = "fn greet(name: &str) -> String { format!(\"hi {name}\") }\nfn main() {\n    let x = greet(\"world\");\n    println!(\"{x}\");\n}\n";
        client
            .did_change(&main_path, sample)
            .await
            .expect("didChange sample");
        tokio::time::sleep(std::time::Duration::from_millis(400)).await;
        let hover = client.request_hover(&main_path, 3, 9).await.expect("hover");
        assert!(
            hover.is_some_and(|h| h.markdown.contains("String")),
            "expected hover type info for x"
        );
        let defs = client
            .request_definition(&main_path, 3, 14)
            .await
            .expect("definition");
        assert!(!defs.is_empty(), "expected definition for greet");
        let sig = client
            .request_signature_help(&main_path, 3, 19)
            .await
            .expect("signatureHelp");
        assert!(
            sig.is_some_and(|s| s.label.contains("greet")),
            "expected signature help for greet"
        );
        let syms = client
            .request_document_symbols(&main_path)
            .await
            .expect("documentSymbol");
        assert!(
            syms.iter().any(|s| s.name == "greet"),
            "expected greet symbol"
        );

        client.stop().await.expect("stop");
    }
}
