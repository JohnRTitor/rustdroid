//! PTY and SSH terminal session management for RustDroid.

pub mod manager;
pub mod models;
pub mod pty_session;
pub mod session;
pub mod ssh_session;

use {manager::TerminalManager, std::sync::LazyLock};

/// The terminal sessions of the app.
///
/// A process-global value is never dropped: a session is released by the
/// stream loop that reads it or by `kill_terminal`, not by a `Drop` impl of
/// the manager.
static GLOBAL_TERMINAL_MANAGER: LazyLock<TerminalManager> = LazyLock::new(TerminalManager::new);

#[must_use]
pub fn get_terminal_manager() -> &'static TerminalManager {
    &GLOBAL_TERMINAL_MANAGER
}

#[cfg(test)]
mod tests {
    use {
        super::*,
        rustdroid_runtime::{
            env::{default_ld_library_path_env, default_path_env},
            paths::{toolchain_bin_dirs, toolchain_lib_dirs},
            test_support::{EnvGuard, ensure_paths, lock_env},
        },
        std::{collections::HashMap, thread, time::Duration},
    };

    #[allow(
        clippy::await_holding_lock,
        reason = "the environment lock serialises the process-global PATH for the whole test on purpose"
    )]
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_spawn_and_interact_terminal() {
        let _env_guard = lock_env();

        let mgr = TerminalManager::new();
        let session_id = mgr
            .spawn_session(".", None, HashMap::new(), 24, 80)
            .expect("Failed to spawn session");

        assert!(session_id > 0);
        assert!(mgr.is_alive(session_id));

        mgr.write_data(session_id, b"printf 'HELLO_%s\\n' RUSTDROID\n")
            .expect("Failed to write to terminal");

        let mut output = String::new();
        let deadline = std::time::Instant::now() + Duration::from_secs(30);
        while std::time::Instant::now() < deadline && !output.contains("HELLO_RUSTDROID") {
            tokio::time::sleep(Duration::from_millis(50)).await;
            output.push_str(&String::from_utf8_lossy(
                &mgr.read_data(session_id).expect("Failed to read"),
            ));
        }
        assert!(
            output.contains("HELLO_RUSTDROID"),
            "the shell output is read: {output}"
        );

        mgr.resize(session_id, 30, 100)
            .expect("Failed to resize session");

        mgr.kill(session_id).expect("Failed to kill session");
        assert!(!mgr.is_alive(session_id));
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_a_dead_session_is_released_and_a_live_one_kept() {
        let mgr = TerminalManager::new();
        let (live_id, dead_id) = {
            let _env_guard = lock_env();
            let live_id = mgr
                .spawn_session(".", None, HashMap::new(), 24, 80)
                .expect("Failed to spawn the live session");
            let dead_id = mgr
                .spawn_session(".", Some("true".to_string()), HashMap::new(), 24, 80)
                .expect("Failed to spawn the short session");
            (live_id, dead_id)
        };

        let deadline = std::time::Instant::now() + Duration::from_secs(30);
        while std::time::Instant::now() < deadline && mgr.is_alive(dead_id) {
            thread::sleep(Duration::from_millis(50));
        }
        assert!(
            !mgr.is_registered(dead_id),
            "the observed dead session must be released"
        );
        assert!(mgr.is_registered(live_id), "the live session stays");

        let swept_id = {
            let _env_guard = lock_env();
            mgr.spawn_session(".", Some("true".to_string()), HashMap::new(), 24, 80)
                .expect("Failed to spawn the unpolled session")
        };
        let deadline = std::time::Instant::now() + Duration::from_secs(30);
        while std::time::Instant::now() < deadline && mgr.peek_alive(swept_id) {
            thread::sleep(Duration::from_millis(50));
        }

        let sessions = mgr.live_session_ids();
        assert!(
            !sessions.contains(&swept_id),
            "the listing hides the exited session: {sessions:?}"
        );
        assert!(
            mgr.is_registered(swept_id),
            "the unobserved session stays registered until its death is observed"
        );

        assert!(!mgr.is_alive(swept_id));
        assert!(
            !mgr.is_registered(swept_id),
            "the observed session is released"
        );
        assert!(
            mgr.live_session_ids().contains(&live_id),
            "the live session must survive"
        );

        mgr.kill(live_id).expect("Failed to kill the live session");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_a_command_with_arguments_runs_through_the_shell() {
        let _env_guard = lock_env();

        let mgr = TerminalManager::new();
        let session_id = mgr
            .spawn_session(
                ".",
                Some("printf '%s|' one 'two words'".to_string()),
                HashMap::new(),
                24,
                80,
            )
            .expect("Failed to spawn session");

        let mut output = String::new();
        let deadline = std::time::Instant::now() + Duration::from_secs(30);
        while std::time::Instant::now() < deadline && !output.contains("one|two words|") {
            thread::sleep(Duration::from_millis(100));
            output.push_str(&String::from_utf8_lossy(
                &mgr.read_data(session_id).expect("Failed to read"),
            ));
        }

        mgr.kill(session_id).expect("Failed to kill session");

        assert!(
            output.contains("one|two words|"),
            "The shell must split the arguments of the command: {output}"
        );
    }

    #[test]
    fn test_default_path_env_contains_toolchain_bin_dirs() {
        let _env_guard = lock_env();
        ensure_paths();

        let path = default_path_env(None);
        let entries: Vec<&str> = path.split(':').collect();

        for bin_dir in toolchain_bin_dirs() {
            assert!(
                entries.contains(&bin_dir.as_str()),
                "PATH must contain the toolchain bin directory {bin_dir}: {path}"
            );
        }

        assert!(
            path.ends_with("/system/bin:/bin:/usr/bin"),
            "PATH must end with the system directories: {path}"
        );
    }

    #[test]
    fn test_default_ld_library_path_env_contains_toolchain_lib_dirs() {
        let _env_guard = lock_env();
        ensure_paths();

        let value = default_ld_library_path_env();
        let entries: Vec<&str> = value.split(':').collect();

        for lib_dir in toolchain_lib_dirs() {
            assert!(
                entries.contains(&lib_dir.as_str()),
                "LD_LIBRARY_PATH must contain the toolchain lib directory {lib_dir}: {value}"
            );
        }
    }

    #[test]
    fn test_default_ld_library_path_env_keeps_inherited_value() {
        ensure_paths();
        let _env_guard = EnvGuard::set("LD_LIBRARY_PATH", "/tmp/rustdroid-inherited-lib");
        let value = default_ld_library_path_env();

        assert!(
            value.ends_with("/tmp/rustdroid-inherited-lib"),
            "LD_LIBRARY_PATH must keep the inherited value: {value}"
        );
        let lib_dirs = toolchain_lib_dirs();
        assert!(!lib_dirs.is_empty(), "the runtime paths must be installed");
        for lib_dir in lib_dirs {
            assert!(
                value.split(':').any(|entry| entry == lib_dir),
                "LD_LIBRARY_PATH must contain the toolchain lib directory {lib_dir}: {value}"
            );
        }
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_terminal_session_exposes_toolchain_environment() {
        let _env_guard = lock_env();
        ensure_paths();

        let mgr = TerminalManager::new();
        let session_id = mgr
            .spawn_session(".", None, HashMap::new(), 24, 80)
            .expect("Failed to spawn session");

        let bin_dir = toolchain_bin_dirs().first().cloned().unwrap_or_default();
        let lib_dir = toolchain_lib_dirs().first().cloned().unwrap_or_default();

        mgr.write_data(
            session_id,
            format!(
                "echo RUSTDROID_ENV_\"BEGIN\"\n\
                 case \":$PATH:\" in *:{bin_dir}:*) echo RUSTDROID_PATH_\"OK\";; *) echo RUSTDROID_PATH_\"MISSING\";; esac\n\
                 case \":$LD_LIBRARY_PATH:\" in *:{lib_dir}:*) echo RUSTDROID_LD_\"OK\";; *) echo RUSTDROID_LD_\"MISSING\";; esac\n\
                 echo RUSTDROID_ENV_\"END\"\n"
            )
            .as_bytes(),
        )
        .expect("Failed to write to terminal");

        let mut output = String::new();
        let deadline = std::time::Instant::now() + Duration::from_secs(30);
        while std::time::Instant::now() < deadline && !output.contains("RUSTDROID_ENV_END") {
            thread::sleep(Duration::from_millis(100));
            let data = mgr.read_data(session_id).expect("Failed to read");
            output.push_str(&String::from_utf8_lossy(&data));
        }

        mgr.kill(session_id).expect("Failed to kill session");

        assert!(
            output.contains("RUSTDROID_ENV_END"),
            "Terminal did not report its environment: {output}"
        );
        assert!(
            output.contains("RUSTDROID_PATH_OK"),
            "Terminal PATH must contain the toolchain bin directory: {output}"
        );
        assert!(
            output.contains("RUSTDROID_LD_OK"),
            "Terminal LD_LIBRARY_PATH must contain the toolchain lib directory: {output}"
        );
    }
}
