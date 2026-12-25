pub mod digest;
pub mod downloader;
pub mod manager;
pub mod models;

#[cfg(test)]
mod tests {
    use {
        super::{
            digest::Sha256Digest,
            manager::{
                ArchiveLimits, clear_stale_dir_removal_failure, fail_stale_dir_removal,
                get_toolchain_info, get_toolchain_info_async_with_path,
                get_toolchain_info_with_path, sha256_file, unpack_toolchain_archive,
                unpack_toolchain_archive_with_limits,
            },
        },
        std::{
            fs,
            io::Write,
            path::{Path, PathBuf},
        },
        tempfile::tempdir,
        zip::{ZipWriter, write::SimpleFileOptions},
    };

    /// Write a ZIP archive containing [entries] to [path] and return its path.
    fn write_zip_archive(path: &Path, entries: &[(&str, &str)]) -> PathBuf {
        let payload: Vec<(&str, &[u8])> = entries
            .iter()
            .map(|(name, content)| (*name, content.as_bytes()))
            .collect();
        write_zip_archive_bytes(path, &payload)
    }

    /// Write a ZIP archive containing the binary [entries] to [path].
    fn write_zip_archive_bytes(path: &Path, entries: &[(&str, &[u8])]) -> PathBuf {
        let file = fs::File::create(path).expect("Failed to create zip file");
        let mut writer = ZipWriter::new(file);
        let options = SimpleFileOptions::default();

        for (name, content) in entries {
            writer
                .start_file(*name, options)
                .expect("Failed to start file in zip");
            writer.write_all(content).expect("Failed to write to zip");
        }

        writer.finish().expect("Failed to finish zip");
        path.to_path_buf()
    }

    /// Write a ZIP archive whose entries carry an explicit Unix mode.
    fn write_zip_archive_with_modes(path: &Path, entries: &[(&str, &str, u32)]) -> PathBuf {
        let file = fs::File::create(path).expect("Failed to create zip file");
        let mut writer = ZipWriter::new(file);

        for (name, content, mode) in entries {
            let options = SimpleFileOptions::default().unix_permissions(*mode);
            writer
                .start_file(*name, options)
                .expect("Failed to start file in zip");
            writer
                .write_all(content.as_bytes())
                .expect("Failed to write to zip");
        }

        writer.finish().expect("Failed to finish zip");
        path.to_path_buf()
    }

    /// Write a tar.xz archive containing [entries] to [path] and return its
    /// path.
    fn write_tar_xz_archive(path: &Path, entries: &[(&str, &str, u32)]) -> PathBuf {
        let mut tar_bytes = Vec::new();
        {
            let mut builder = tar::Builder::new(&mut tar_bytes);
            for (name, content, mode) in entries {
                let mut header = tar::Header::new_gnu();
                header.set_size(content.len() as u64);
                header.set_mode(*mode);
                header.set_cksum();
                builder
                    .append_data(&mut header, *name, content.as_bytes())
                    .expect("Failed to append a tar entry");
            }
            builder.finish().expect("Failed to finish the tar archive");
        }

        let file = fs::File::create(path).expect("Failed to create tar.xz file");
        let mut writer = lzma_rust2::XzWriter::new(file, lzma_rust2::XzOptions::with_preset(1))
            .expect("Failed to create the xz writer");
        writer
            .write_all(&tar_bytes)
            .expect("Failed to write the xz stream");
        writer.finish().expect("Failed to finish the xz stream");
        path.to_path_buf()
    }

    /// Path of the target directory as string, for the installer API.
    fn target_dir_str(path: &Path) -> String {
        path.to_string_lossy().to_string()
    }

    /// The digest of the archive at `zip_path`.
    fn digest_of(zip_path: &Path) -> Sha256Digest {
        sha256_file(zip_path)
            .expect("Failed to compute checksum")
            .parse()
            .expect("a computed checksum is valid")
    }

    /// Mark the first entry of the ZIP archive at [path] as a symbolic link.
    ///
    /// The ZIP writer of the `zip` crate cannot express file type bits, so the
    /// external attributes of the central directory record are patched - this
    /// is exactly how Unix tools store symbolic links inside an archive.
    fn mark_zip_entry_as_symlink(path: &Path) {
        const CENTRAL_HEADER_SIGNATURE: [u8; 4] = [0x50, 0x4b, 0x01, 0x02];
        const EXTERNAL_ATTRIBUTES_OFFSET: usize = 38;

        let mut bytes = fs::read(path).expect("Failed to read zip file");
        let header = bytes
            .windows(CENTRAL_HEADER_SIGNATURE.len())
            .position(|window| window == CENTRAL_HEADER_SIGNATURE)
            .expect("Central directory header not found in zip file");

        let attributes = 0o120_777_u32 << 16;
        let start = header + EXTERNAL_ATTRIBUTES_OFFSET;
        bytes[start..start + 4].copy_from_slice(&attributes.to_le_bytes());

        fs::write(path, &bytes).expect("Failed to write patched zip file");
    }

    /// Overwrite the uncompressed size that the archive at [path] declares for
    /// its entry with [size] bytes.
    ///
    /// The ZIP writer always stores the real size of the payload, so the size
    /// fields of the local and of the central directory header are patched -
    /// this is how a hostile archive announces a gigantic payload.
    fn patch_declared_uncompressed_size(path: &Path, size: u32) {
        const LOCAL_HEADER_SIGNATURE: [u8; 4] = [0x50, 0x4b, 0x03, 0x04];
        const LOCAL_UNCOMPRESSED_SIZE_OFFSET: usize = 22;
        const CENTRAL_HEADER_SIGNATURE: [u8; 4] = [0x50, 0x4b, 0x01, 0x02];
        const CENTRAL_UNCOMPRESSED_SIZE_OFFSET: usize = 24;

        let mut bytes = fs::read(path).expect("Failed to read zip file");

        let local = bytes
            .windows(LOCAL_HEADER_SIGNATURE.len())
            .position(|window| window == LOCAL_HEADER_SIGNATURE)
            .expect("Local file header not found in zip file");
        let start = local + LOCAL_UNCOMPRESSED_SIZE_OFFSET;
        bytes[start..start + 4].copy_from_slice(&size.to_le_bytes());

        let central = bytes
            .windows(CENTRAL_HEADER_SIGNATURE.len())
            .position(|window| window == CENTRAL_HEADER_SIGNATURE)
            .expect("Central directory header not found in zip file");
        let start = central + CENTRAL_UNCOMPRESSED_SIZE_OFFSET;
        bytes[start..start + 4].copy_from_slice(&size.to_le_bytes());

        fs::write(path, &bytes).expect("Failed to write patched zip file");
    }

    /// The staging directories that are left over inside [dir].
    fn leftover_staging_dirs(dir: &Path) -> Vec<PathBuf> {
        let Ok(entries) = fs::read_dir(dir) else {
            return Vec::new();
        };

        entries
            .filter_map(std::result::Result::ok)
            .map(|entry| entry.path())
            .filter(|path| {
                path.file_name()
                    .and_then(|name| name.to_str())
                    .is_some_and(|name| name.starts_with(".rustdroid-staging-"))
            })
            .collect()
    }

    /// Whether the file at [path] carries an executable bit.
    #[cfg(unix)]
    fn is_executable(path: &Path) -> bool {
        use std::os::unix::fs::PermissionsExt;

        fs::metadata(path)
            .expect("Failed to read file metadata")
            .permissions()
            .mode()
            & 0o111
            != 0
    }

    /// The permission bits of the file at [path].
    #[cfg(unix)]
    fn mode_of(path: &Path) -> u32 {
        use std::os::unix::fs::PermissionsExt;

        fs::metadata(path)
            .expect("Failed to read file metadata")
            .permissions()
            .mode()
            & 0o777
    }

    /// Makes the removal of the stale staging directories fail.
    ///
    /// The permissions of the file system are the only reason a leftover
    /// cannot be removed, and `root` bypasses them. The guard therefore
    /// simulates the failure for the current thread.
    struct StaleDirRemovalGuard {
        _private: (),
    }

    impl StaleDirRemovalGuard {
        /// Make the removal of the stale staging directories fail.
        fn new() -> Self {
            fail_stale_dir_removal();
            Self { _private: () }
        }
    }

    impl Drop for StaleDirRemovalGuard {
        fn drop(&mut self) {
            clear_stale_dir_removal_failure();
        }
    }

    /// The entries of the directory at [path].
    fn dir_entries(path: &Path) -> Vec<PathBuf> {
        let Ok(entries) = fs::read_dir(path) else {
            return Vec::new();
        };

        entries
            .filter_map(std::result::Result::ok)
            .map(|entry| entry.path())
            .collect()
    }

    /// The effective user id of the current process.
    ///
    /// The `/proc` file system reports the effective user of the process
    /// without a libc binding: the `Uid` line of the status file lists the
    /// real, the effective, the saved set and the file system user id of the
    /// process. `None` is returned when the user id cannot be determined,
    /// for example on the Unix systems that do not provide `/proc`.
    #[cfg(unix)]
    fn effective_uid() -> Option<u32> {
        let status = fs::read_to_string("/proc/self/status").ok()?;
        let line = status.lines().find(|line| line.starts_with("Uid:"))?;
        let mut fields = line.split_whitespace().skip(1);

        // The first field is the real user id, the second one the effective
        // user id.
        fields.next()?;
        fields.next()?.parse::<u32>().ok()
    }

    #[test]
    fn test_get_toolchain_info() {
        // The environment is process global: keep the test away from the
        // tests that temporarily modify `PATH`.
        let _env_guard = rustdroid_runtime::test_support::lock_env();

        let info = get_toolchain_info(None).expect("Failed to get toolchain info");
        // In local Linux / Nix dev environment rustc is available on PATH
        assert!(info.is_installed());
        assert!(info.rustc.version.is_some());
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn test_get_toolchain_info_async_probes_versions_and_size() {
        use std::os::unix::fs::PermissionsExt;

        let dir = tempdir().expect("Failed to create tempdir");
        let bin = dir.path().join("bin");
        fs::create_dir_all(&bin).expect("Failed to create bin dir");
        let rustc = bin.join("rustc");
        fs::write(&rustc, "#!/bin/sh\necho rustc 1.85.0\n").expect("Failed to write rustc");
        fs::set_permissions(&rustc, fs::Permissions::from_mode(0o755))
            .expect("Failed to make rustc executable");
        fs::write(dir.path().join("payload.bin"), vec![0u8; 2 * 1024 * 1024])
            .expect("Failed to write payload");

        // The tools the directory does not contain must not be picked up
        // from the PATH of the host.
        let empty_path = tempdir().expect("Failed to create tempdir");
        let search_path = empty_path.path().to_string_lossy().to_string();

        let info = get_toolchain_info_async_with_path(
            Some(dir.path().to_string_lossy().to_string()),
            &search_path,
        )
        .await;

        assert!(info.is_installed());
        assert!(info.rustc.available);
        assert_eq!(info.rustc.version.as_deref(), Some("rustc 1.85.0"));
        // The missing binaries are not probed into a fake version.
        assert!(!info.cargo.available);
        assert_eq!(info.cargo.version, None);
        assert!(!info.rust_analyzer.available);
        assert_eq!(info.rust_analyzer.version, None);
        // The blocking directory walk is joined and its size is reported.
        assert_eq!(info.disk_usage_mb, 2);
    }

    /// Writes an executable shell script `bin/<name>` into [dir].
    #[cfg(unix)]
    fn write_tool(dir: &Path, name: &str, body: &str) {
        use std::os::unix::fs::PermissionsExt;

        let bin = dir.join("bin");
        fs::create_dir_all(&bin).expect("Failed to create bin dir");
        let tool = bin.join(name);
        fs::write(&tool, body).expect("Failed to write the tool");
        fs::set_permissions(&tool, fs::Permissions::from_mode(0o755))
            .expect("Failed to make the tool executable");
    }

    #[test]
    #[cfg(unix)]
    fn test_toolchain_probes_each_tool_independently() {
        let dir = tempdir().expect("Failed to create tempdir");
        write_tool(dir.path(), "cargo", "#!/bin/sh\necho cargo 1.85.0\n");

        let empty_path = tempdir().expect("Failed to create tempdir");
        let search_path = empty_path.path().to_string_lossy().to_string();

        let info = get_toolchain_info_with_path(
            Some(dir.path().to_string_lossy().to_string()),
            &search_path,
        );

        assert!(info.cargo.available);
        assert_eq!(info.cargo.version.as_deref(), Some("cargo 1.85.0"));
        // A missing tool is not reported as available just because a
        // sibling exists.
        assert!(!info.rustc.available);
        assert!(!info.rust_analyzer.available);
        assert!(info.is_installed(), "Cargo alone can build");
    }

    #[test]
    #[cfg(unix)]
    fn test_the_language_server_alone_does_not_mark_the_toolchain_installed() {
        let dir = tempdir().expect("Failed to create tempdir");
        write_tool(
            dir.path(),
            "rust-analyzer",
            "#!/bin/sh\necho rust-analyzer 1.85.0\n",
        );

        let empty_path = tempdir().expect("Failed to create tempdir");
        let search_path = empty_path.path().to_string_lossy().to_string();

        let info = get_toolchain_info_with_path(
            Some(dir.path().to_string_lossy().to_string()),
            &search_path,
        );

        assert!(info.rust_analyzer.available);
        assert!(
            !info.is_installed(),
            "the language server alone cannot build anything"
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_a_found_but_broken_tool_is_available_without_a_version() {
        let dir = tempdir().expect("Failed to create tempdir");
        write_tool(dir.path(), "cargo", "#!/bin/sh\nexit 1\n");

        let empty_path = tempdir().expect("Failed to create tempdir");
        let search_path = empty_path.path().to_string_lossy().to_string();

        let info = get_toolchain_info_with_path(
            Some(dir.path().to_string_lossy().to_string()),
            &search_path,
        );

        assert!(info.cargo.available, "the binary exists");
        assert_eq!(info.cargo.version, None, "but it reports no version");
    }

    #[test]
    #[cfg(unix)]
    fn test_a_tool_on_the_path_is_found_when_the_toolchain_lacks_it() {
        let path_dir = tempdir().expect("Failed to create tempdir");
        write_tool(path_dir.path(), "cargo", "#!/bin/sh\necho cargo 1.85.0\n");

        let empty_toolchain = tempdir().expect("Failed to create tempdir");
        let info = get_toolchain_info_with_path(
            Some(empty_toolchain.path().to_string_lossy().to_string()),
            &path_dir.path().join("bin").to_string_lossy(),
        );

        assert!(info.cargo.available);
        assert_eq!(info.cargo.version.as_deref(), Some("cargo 1.85.0"));
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn test_the_async_probe_falls_back_to_the_search_path() {
        let path_dir = tempdir().expect("Failed to create tempdir");
        write_tool(
            path_dir.path(),
            "rust-analyzer",
            "#!/bin/sh\necho rust-analyzer 1.85.0\n",
        );

        let empty_toolchain = tempdir().expect("Failed to create tempdir");
        let info = get_toolchain_info_async_with_path(
            Some(empty_toolchain.path().to_string_lossy().to_string()),
            &path_dir.path().join("bin").to_string_lossy(),
        )
        .await;

        assert!(info.rust_analyzer.available);
        assert_eq!(
            info.rust_analyzer.version.as_deref(),
            Some("rust-analyzer 1.85.0")
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_the_toolchain_directory_wins_over_the_search_path() {
        let toolchain = tempdir().expect("Failed to create tempdir");
        write_tool(
            toolchain.path(),
            "cargo",
            "#!/bin/sh\necho cargo toolchain\n",
        );
        let path_dir = tempdir().expect("Failed to create tempdir");
        write_tool(path_dir.path(), "cargo", "#!/bin/sh\necho cargo path\n");

        let info = get_toolchain_info_with_path(
            Some(toolchain.path().to_string_lossy().to_string()),
            &path_dir.path().join("bin").to_string_lossy(),
        );

        assert_eq!(info.cargo.version.as_deref(), Some("cargo toolchain"));
    }

    #[test]
    #[cfg(unix)]
    fn test_a_non_executable_file_on_the_path_is_not_a_tool() {
        let path_dir = tempdir().expect("Failed to create tempdir");
        let bin = path_dir.path().join("bin");
        fs::create_dir_all(&bin).expect("Failed to create bin dir");
        // A file without the execute bit: the OS would refuse to run it.
        fs::write(bin.join("cargo"), "#!/bin/sh\necho cargo 1.85.0\n")
            .expect("Failed to write cargo");

        let empty_toolchain = tempdir().expect("Failed to create tempdir");
        let info = get_toolchain_info_with_path(
            Some(empty_toolchain.path().to_string_lossy().to_string()),
            &bin.to_string_lossy(),
        );

        assert!(!info.cargo.available);
    }

    #[test]
    fn test_sha256_file_matches_known_digest() {
        let dir = tempdir().expect("Failed to create tempdir");
        let file_path = dir.path().join("payload.bin");
        fs::write(&file_path, b"rustdroid").expect("Failed to write payload");

        let digest = sha256_file(&file_path).expect("Failed to compute checksum");

        // Reference digest of the ASCII string "rustdroid".
        assert_eq!(
            digest,
            "b97c86e752fd3bed8edca3434712cb5d3d6551801626d5677cbe16b032105edf"
        );
        assert_eq!(digest.len(), 64);
        assert!(digest.chars().all(|c| c.is_ascii_hexdigit()));
        assert_eq!(digest, digest.to_lowercase());
    }

    #[test]
    fn test_unpack_toolchain_archive_installs_with_matching_checksum() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        // The checksum is canonicalised on parse (uppercase input is accepted).
        let upper: Sha256Digest = digest.as_str().to_uppercase().parse().unwrap();
        let info = unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&upper))
            .expect("Failed to install toolchain from file");

        assert!(info.is_installed());
        assert_eq!(info.install_path, target_dir_str(&target_dir));
        assert!(target_dir.join("bin/rustc").exists());
    }

    #[test]
    fn test_unpack_toolchain_archive_installs_a_tar_xz_archive() {
        let dir = tempdir().expect("Failed to create tempdir");
        let archive_path = write_tar_xz_archive(
            &dir.path().join("toolchain.tar.xz"),
            &[
                ("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n", 0o755),
                ("lib/libstd.so", "library", 0o644),
            ],
        );

        let digest = digest_of(&archive_path);
        let target_dir = dir.path().join("toolchain");

        let info =
            unpack_toolchain_archive(&archive_path, &target_dir_str(&target_dir), Some(&digest))
                .expect("Failed to install the tar.xz toolchain");

        assert!(info.is_installed());
        assert_eq!(
            fs::read_to_string(target_dir.join("bin/rustc")).expect("rustc is extracted"),
            "#!/bin/sh\necho rustc 1.85.0\n"
        );
        assert!(target_dir.join("lib/libstd.so").exists());
    }

    #[test]
    fn test_unpack_toolchain_archive_accepts_the_tar_root_entry() {
        let dir = tempdir().expect("Failed to create tempdir");
        let path = dir.path().join("toolchain.tar.xz");

        // `tar -c .` stores the archive root as a `./` directory entry, every
        // path of the archive starts with `./`. The root entry names the
        // target directory itself and must not be refused as escaping it.
        let mut tar_bytes = Vec::new();
        {
            let mut builder = tar::Builder::new(&mut tar_bytes);
            let mut root = tar::Header::new_gnu();
            root.set_entry_type(tar::EntryType::Directory);
            root.set_size(0);
            root.set_mode(0o755);
            root.set_cksum();
            builder
                .append_data(&mut root, "./", &[][..])
                .expect("Failed to append the root entry");

            let mut header = tar::Header::new_gnu();
            header.set_size(6);
            header.set_mode(0o755);
            header.set_cksum();
            builder
                .append_data(&mut header, "./bin/rustc", &b"binary"[..])
                .expect("Failed to append a file");
            builder.finish().expect("Failed to finish the tar archive");
        }

        let file = fs::File::create(&path).expect("Failed to create tar.xz file");
        let mut writer = lzma_rust2::XzWriter::new(file, lzma_rust2::XzOptions::with_preset(1))
            .expect("Failed to create the xz writer");
        writer
            .write_all(&tar_bytes)
            .expect("Failed to write the xz stream");
        writer.finish().expect("Failed to finish the xz stream");

        let digest = digest_of(&path);
        let target_dir = dir.path().join("toolchain");

        unpack_toolchain_archive(&path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install the tar.xz toolchain");

        assert_eq!(
            fs::read(target_dir.join("bin/rustc")).expect("rustc is extracted"),
            b"binary"
        );
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_accepts_the_zip_root_entry() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = dir.path().join("toolchain.zip");

        // A ZIP archive of a directory tree carries a `./` directory entry as
        // well: the entry names the target directory itself.
        let file = fs::File::create(&zip_path).expect("Failed to create zip file");
        let mut writer = ZipWriter::new(file);
        let options = SimpleFileOptions::default();
        writer
            .add_directory("./", options)
            .expect("Failed to add the root directory");
        writer
            .start_file("./bin/rustc", options)
            .expect("Failed to start file in zip");
        writer.write_all(b"binary").expect("Failed to write to zip");
        writer.finish().expect("Failed to finish zip");

        let target_dir = dir.path().join("toolchain");
        let digest = digest_of(&zip_path);

        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        assert_eq!(
            fs::read(target_dir.join("bin/rustc")).expect("rustc is extracted"),
            b"binary"
        );
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_skips_tar_links() {
        let dir = tempdir().expect("Failed to create tempdir");
        let path = dir.path().join("toolchain.tar.xz");

        // A tar archive with a regular file and a symlink next to it.
        let mut tar_bytes = Vec::new();
        {
            let mut builder = tar::Builder::new(&mut tar_bytes);
            let mut header = tar::Header::new_gnu();
            header.set_size(6);
            header.set_mode(0o755);
            header.set_cksum();
            builder
                .append_data(&mut header, "bin/rustc", &b"binary"[..])
                .expect("Failed to append a file");

            let mut link = tar::Header::new_gnu();
            link.set_entry_type(tar::EntryType::Symlink);
            link.set_size(0);
            link.set_mode(0o777);
            link.set_cksum();
            builder
                .append_link(&mut link, "bin/evil", "/etc/passwd")
                .expect("Failed to append a symlink");
            builder.finish().expect("Failed to finish the tar archive");
        }
        let file = fs::File::create(&path).expect("Failed to create tar.xz file");
        let mut writer = lzma_rust2::XzWriter::new(file, lzma_rust2::XzOptions::with_preset(1))
            .expect("Failed to create the xz writer");
        writer
            .write_all(&tar_bytes)
            .expect("Failed to write the xz stream");
        writer.finish().expect("Failed to finish the xz stream");

        let digest = digest_of(&path);
        let target_dir = dir.path().join("toolchain");
        unpack_toolchain_archive(&path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install the tar.xz toolchain");

        assert!(target_dir.join("bin/rustc").exists());
        // The link is never materialised.
        assert!(!target_dir.join("bin/evil").exists());
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_an_unsupported_format() {
        let dir = tempdir().expect("Failed to create tempdir");
        let path = dir.path().join("toolchain.bin");
        fs::write(&path, b"not an archive at all").expect("Failed to write the file");
        let digest = digest_of(&path);

        let target_dir = dir.path().join("toolchain");
        let error = unpack_toolchain_archive(&path, &target_dir_str(&target_dir), Some(&digest))
            .expect_err("An unknown format must be refused");

        assert!(
            error
                .to_string()
                .contains("Unsupported toolchain archive format")
        );
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_missing_checksum() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );

        // A missing checksum must fail the installation: an unverified
        // archive must never be installed as a toolchain.
        let target_dir = dir.path().join("toolchain-missing");
        let error = unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), None)
            .expect_err("Installation should fail without a checksum");

        assert!(error.to_string().contains(
            "Refusing to install the toolchain archive without an expected SHA-256 checksum"
        ));
        // Nothing may be extracted when the verification is skipped.
        assert!(!target_dir.exists());
        assert!(!target_dir.join("bin/rustc").exists());
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_wrong_checksum() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );
        let target_dir = dir.path().join("toolchain");

        let wrong_digest: Sha256Digest = "0".repeat(64).parse().unwrap();
        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&wrong_digest))
                .expect_err("Installation should fail on checksum mismatch");

        assert!(error.to_string().contains("checksum mismatch"));
        // Nothing may be extracted when the verification fails.
        assert!(!target_dir.join("bin/rustc").exists());
    }

    #[test]
    fn test_a_malformed_digest_is_rejected_before_installation() {
        let error = "not-a-valid-sha256"
            .parse::<Sha256Digest>()
            .expect_err("a malformed digest is rejected");

        assert!(
            error
                .to_string()
                .contains("Invalid expected SHA-256 checksum")
        );
    }

    #[test]
    fn test_unpack_toolchain_archive_extracts_content_after_checksum_pass() {
        let dir = tempdir().expect("Failed to create tempdir");

        // A payload that is large enough to be copied in several chunks.
        let payload: Vec<u8> = (0..256 * 1024)
            .map(|index| u8::try_from(index % 251).expect("the remainder is below 251"))
            .collect();
        let zip_path = write_zip_archive_bytes(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", &payload), ("share/doc/readme.txt", b"docs")],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        // The archive is hashed and extracted from the same file handle, so
        // the payload has to be complete after the checksum pass.
        let extracted =
            fs::read(target_dir.join("bin/rustc")).expect("Failed to read extracted file");
        assert_eq!(extracted, payload);
        assert_eq!(
            fs::read(target_dir.join("share/doc/readme.txt"))
                .expect("Failed to read extracted file"),
            b"docs"
        );
    }

    #[test]
    fn test_unpack_toolchain_archive_installs_many_entries() {
        const ENTRY_COUNT: usize = 1_000;

        let dir = tempdir().expect("Failed to create tempdir");

        // An archive with many entries in a few directories, like the real
        // toolchain archives.
        let file =
            fs::File::create(dir.path().join("toolchain.zip")).expect("Failed to create zip");
        let mut writer = ZipWriter::new(file);
        let options = SimpleFileOptions::default();
        for index in 0..ENTRY_COUNT {
            let name = format!("lib/sub{}/file{index}.txt", index % 8);
            writer
                .start_file(name, options)
                .expect("Failed to start file in zip");
            writer
                .write_all(format!("payload {index}\n").as_bytes())
                .expect("Failed to write to zip");
        }
        writer.finish().expect("Failed to finish zip");

        let zip_path = dir.path().join("toolchain.zip");
        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        for index in 0..ENTRY_COUNT {
            let path = target_dir.join(format!("lib/sub{}/file{index}.txt", index % 8));
            assert_eq!(
                fs::read_to_string(&path).expect("Failed to read extracted file"),
                format!("payload {index}\n")
            );
        }

        // The staging directory has to be gone.
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_rolls_back_failed_extraction() {
        let dir = tempdir().expect("Failed to create tempdir");

        // The first entry is harmless, the second one escapes the target.
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n"),
                ("../evil.sh", "echo pwned\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("Installation should fail on zip-slip entry");

        assert!(
            error
                .to_string()
                .contains("Refusing to extract toolchain entry")
        );
        // The malicious entry must not be written, neither inside nor
        // outside of the target directory.
        assert!(!dir.path().join("evil.sh").exists());
        assert!(!target_dir.join("evil.sh").exists());
        // The safe entry must not survive the failed installation either.
        assert!(!target_dir.join("bin/rustc").exists());
        // The staging directory has to be gone.
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_keeps_existing_toolchain_files() {
        let dir = tempdir().expect("Failed to create tempdir");
        let target_dir = dir.path().join("toolchain");

        // A file of another archive is already installed.
        fs::create_dir_all(target_dir.join("bin")).expect("Failed to create target dir");
        fs::write(target_dir.join("bin/cargo"), "old cargo\n").expect("Failed to write file");
        fs::write(target_dir.join("keep.txt"), "keep me\n").expect("Failed to write file");
        // An outdated version of a file of the new archive.
        fs::write(target_dir.join("bin/rustc"), "outdated rustc\n").expect("Failed to write file");

        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );

        let digest = digest_of(&zip_path);
        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        // The file of the new archive replaces the outdated one.
        assert_eq!(
            fs::read_to_string(target_dir.join("bin/rustc")).expect("Failed to read file"),
            "#!/bin/sh\necho rustc 1.85.0\n"
        );
        // The files of the other archive are untouched.
        assert!(target_dir.join("bin/cargo").exists());
        assert!(target_dir.join("keep.txt").exists());
        assert_eq!(
            fs::read_to_string(target_dir.join("keep.txt")).expect("Failed to read file"),
            "keep me\n"
        );
        // The staging directory has to be gone.
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_marks_bin_entries_executable() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("bin/tool", "#!/bin/sh\necho tool\n"),
                ("share/doc/readme.txt", "documentation\n"),
                ("lib/libdemo.so", "shared library\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        // The binaries of a `bin` directory are executable.
        assert_eq!(mode_of(&target_dir.join("bin/tool")), 0o755);
        // The shared libraries are executable as well.
        assert!(is_executable(&target_dir.join("lib/libdemo.so")));
        // Everything else stays a plain data file.
        assert!(!is_executable(&target_dir.join("share/doc/readme.txt")));
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_keeps_data_files_read_only_in_bin_path() {
        let dir = tempdir().expect("Failed to create tempdir");

        // The install path itself contains a `bin` component: the executable
        // bit must not be derived from the absolute path of the target.
        let target_dir = dir.path().join("bin").join("toolchain");
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("share/doc/readme.txt", "documentation\n"),
                ("lib/libdemo.so", "shared library\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        assert!(!is_executable(&target_dir.join("share/doc/readme.txt")));
        assert!(is_executable(&target_dir.join("lib/libdemo.so")));
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_honours_archive_executable_mode() {
        let dir = tempdir().expect("Failed to create tempdir");

        // The archive records the modes of its entries.
        let zip_path = write_zip_archive_with_modes(
            &dir.path().join("toolchain.zip"),
            &[
                ("tools/helper", "#!/bin/sh\necho helper\n", 0o755),
                ("tools/plain", "plain data\n", 0o644),
            ],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        // The recorded executable bit wins over the path of the entry.
        assert_eq!(mode_of(&target_dir.join("tools/helper")), 0o755);
        assert!(!is_executable(&target_dir.join("tools/plain")));
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_oversized_entry() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/huge.bin", "small payload\n")],
        );

        // The archive announces a payload of 2 GiB.
        patch_declared_uncompressed_size(&zip_path, 2 * 1024 * 1024 * 1024);

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("Installation should fail on an oversized entry");

        assert!(error.to_string().contains("maximum uncompressed size"));
        // The oversized entry must not be written.
        assert!(!target_dir.join("bin/huge.bin").exists());
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_long_entry_name() {
        let dir = tempdir().expect("Failed to create tempdir");
        let long_name = format!("bin/{}", "a".repeat(5000));
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[(long_name.as_str(), "payload\n")],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("Installation should fail on an excessively long entry name");

        assert!(error.to_string().contains("excessively long name"));
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_zip_slip() {
        let dir = tempdir().expect("Failed to create tempdir");

        for (index, malicious_entry) in ["../evil.sh", "bin/../../evil.sh"].iter().enumerate() {
            let zip_path = write_zip_archive(
                &dir.path().join(format!("evil-{index}.zip")),
                &[(malicious_entry, "echo pwned\n")],
            );
            let target_dir = dir.path().join(format!("toolchain-{index}"));

            let digest = digest_of(&zip_path);
            let error =
                unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                    .expect_err("Installation should fail on zip-slip entry");

            assert!(
                error
                    .to_string()
                    .contains("Refusing to extract toolchain entry")
            );
            // The malicious entry must not be written, neither inside nor
            // outside of the target directory.
            assert!(!dir.path().join("evil.sh").exists());
            assert!(!target_dir.join("evil.sh").exists());
        }
    }

    #[test]
    fn test_unpack_toolchain_archive_skips_symlink_entries() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = dir.path().join("symlink.zip");

        let file = fs::File::create(&zip_path).expect("Failed to create zip file");
        let mut writer = ZipWriter::new(file);
        writer
            .start_file("bin/rustc", SimpleFileOptions::default())
            .expect("Failed to start file in zip");
        writer
            .write_all(b"../../etc/passwd")
            .expect("Failed to write to zip");
        writer.finish().expect("Failed to finish zip");
        mark_zip_entry_as_symlink(&zip_path);

        let target_dir = dir.path().join("toolchain");
        let digest = digest_of(&zip_path);
        let _info =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect("Failed to install toolchain from file");

        // The symlink is never materialised.
        assert!(!target_dir.join("bin/rustc").exists());
        assert!(!target_dir.join("bin").exists());
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_preserves_safe_tar_symlinks() {
        let dir = tempdir().expect("Failed to create tempdir");
        let path = dir.path().join("clang.tar.xz");

        // Mirror the real clang_toolchain_aarch64.tar.xz layout: chained
        // symlinks appear before their target binary, plus escaping and
        // chained-escape symlinks that must be skipped/pruned.
        let mut tar_bytes = Vec::new();
        {
            let mut builder = tar::Builder::new(&mut tar_bytes);
            let add_symlink =
                |builder: &mut tar::Builder<&mut Vec<u8>>, name: &str, target: &str| {
                    let mut link = tar::Header::new_gnu();
                    link.set_entry_type(tar::EntryType::Symlink);
                    link.set_size(0);
                    link.set_mode(0o777);
                    link.set_cksum();
                    builder
                        .append_link(&mut link, name, target)
                        .expect("Failed to append symlink");
                };

            add_symlink(&mut builder, "./bin/cc", "clang");
            add_symlink(&mut builder, "./bin/clang", "clang-23");
            add_symlink(&mut builder, "./bin/escape", "../../etc/passwd");
            add_symlink(&mut builder, "./bin/root-link", "..");
            add_symlink(&mut builder, "./sub/dir", "../other");
            add_symlink(
                &mut builder,
                "./bin/chain-escape",
                "../sub/dir/../../etc/passwd",
            );
            add_symlink(&mut builder, "./bin/cross-archive", "llvm-offload-binary");
            add_symlink(&mut builder, "./bin/loop-a", "loop-b");
            add_symlink(&mut builder, "./bin/loop-b", "loop-a");

            let mut header = tar::Header::new_gnu();
            header.set_size(10);
            header.set_mode(0o755);
            header.set_cksum();
            builder
                .append_data(&mut header, "./bin/clang-23", &b"clang-bin!"[..])
                .expect("Failed to append clang-23");
            builder.finish().expect("Failed to finish the tar archive");
        }
        let file = fs::File::create(&path).expect("Failed to create tar.xz file");
        let mut writer = lzma_rust2::XzWriter::new(file, lzma_rust2::XzOptions::with_preset(1))
            .expect("Failed to create the xz writer");
        writer
            .write_all(&tar_bytes)
            .expect("Failed to write the xz stream");
        writer.finish().expect("Failed to finish the xz stream");

        let digest = digest_of(&path);
        let target_dir = dir.path().join("toolchain");
        unpack_toolchain_archive(&path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install the tar.xz toolchain");

        assert_eq!(
            fs::read_link(target_dir.join("bin/clang")).expect("clang symlink exists"),
            Path::new("clang-23")
        );
        assert_eq!(
            fs::read_link(target_dir.join("bin/cc")).expect("cc symlink exists"),
            Path::new("clang")
        );
        assert_eq!(
            fs::read(target_dir.join("bin/cc")).expect("cc resolves to clang-23"),
            b"clang-bin!"
        );
        // A symlink whose target may arrive from another archive is preserved.
        assert_eq!(
            fs::read_link(target_dir.join("bin/cross-archive")).expect("cross-archive symlink"),
            Path::new("llvm-offload-binary")
        );
        // Unsafe and cyclic symlinks are skipped or pruned.
        assert!(fs::symlink_metadata(target_dir.join("bin/escape")).is_err());
        assert!(fs::symlink_metadata(target_dir.join("bin/root-link")).is_err());
        assert!(fs::symlink_metadata(target_dir.join("bin/chain-escape")).is_err());
        assert!(fs::symlink_metadata(target_dir.join("bin/loop-a")).is_err());
        assert!(fs::symlink_metadata(target_dir.join("bin/loop-b")).is_err());
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_preserves_safe_zip_symlinks() {
        let dir = tempdir().expect("Failed to create tempdir");
        let zip_path = dir.path().join("clang.zip");

        let file = fs::File::create(&zip_path).expect("Failed to create zip file");
        let mut writer = ZipWriter::new(file);
        writer
            .start_file("bin/clang", SimpleFileOptions::default())
            .expect("Failed to start symlink entry");
        writer
            .write_all(b"clang-23")
            .expect("Failed to write symlink target");
        writer
            .start_file("bin/clang-23", SimpleFileOptions::default())
            .expect("Failed to start binary entry");
        writer
            .write_all(b"clang-bin!")
            .expect("Failed to write binary");
        writer.finish().expect("Failed to finish zip");
        mark_zip_entry_as_symlink(&zip_path);

        let target_dir = dir.path().join("toolchain");
        let digest = digest_of(&zip_path);
        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install zip toolchain");

        assert_eq!(
            fs::read_link(target_dir.join("bin/clang")).expect("clang symlink exists"),
            Path::new("clang-23")
        );
        assert_eq!(
            fs::read(target_dir.join("bin/clang")).expect("clang resolves to clang-23"),
            b"clang-bin!"
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_replaces_symlink_without_writing_through() {
        let dir = tempdir().expect("Failed to create tempdir");
        let path = dir.path().join("replace.tar.xz");

        let mut tar_bytes = Vec::new();
        {
            let mut builder = tar::Builder::new(&mut tar_bytes);
            let mut victim = tar::Header::new_gnu();
            victim.set_size(8);
            victim.set_mode(0o644);
            victim.set_cksum();
            builder
                .append_data(&mut victim, "lib/original.txt", &b"original"[..])
                .expect("Failed to append victim");

            let mut link = tar::Header::new_gnu();
            link.set_entry_type(tar::EntryType::Symlink);
            link.set_size(0);
            link.set_mode(0o777);
            link.set_cksum();
            builder
                .append_link(&mut link, "lib/alias.txt", "original.txt")
                .expect("Failed to append symlink");

            let mut replacement = tar::Header::new_gnu();
            replacement.set_size(11);
            replacement.set_mode(0o644);
            replacement.set_cksum();
            builder
                .append_data(&mut replacement, "lib/alias.txt", &b"replacement"[..])
                .expect("Failed to append replacement");
            builder.finish().expect("Failed to finish tar");
        }
        let file = fs::File::create(&path).expect("Failed to create tar.xz file");
        let mut writer = lzma_rust2::XzWriter::new(file, lzma_rust2::XzOptions::with_preset(1))
            .expect("Failed to create the xz writer");
        writer
            .write_all(&tar_bytes)
            .expect("Failed to write the xz stream");
        writer.finish().expect("Failed to finish the xz stream");

        let target_dir = dir.path().join("toolchain");
        let digest = digest_of(&path);
        unpack_toolchain_archive(&path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install archive");

        assert_eq!(
            fs::read(target_dir.join("lib/original.txt")).expect("original preserved"),
            b"original"
        );
        assert!(
            !fs::symlink_metadata(target_dir.join("lib/alias.txt"))
                .expect("alias exists")
                .file_type()
                .is_symlink()
        );
        assert_eq!(
            fs::read(target_dir.join("lib/alias.txt")).expect("alias replaced"),
            b"replacement"
        );
    }

    #[test]
    fn test_unpack_toolchain_archive_skips_entries_colliding_with_the_staging_dir() {
        let dir = tempdir().expect("Failed to create tempdir");

        // The staging directory lives inside the target directory: an entry
        // that carries its name would be written into the staging directory
        // and would break the merge of the staged files.
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n"),
                (".rustdroid-staging-4242-0/evil.sh", "echo pwned\n"),
                ("share/.rustdroid-staging-4242-1/evil.sh", "echo pwned\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let info = unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("The installation should skip the colliding entries");

        // The harmless entry is installed.
        assert!(info.is_installed());
        assert!(target_dir.join("bin/rustc").exists());

        // The colliding entries are skipped, they are not written into the
        // target directory.
        assert!(!target_dir.join(".rustdroid-staging-4242-0").exists());
        assert!(!target_dir.join("share/.rustdroid-staging-4242-1").exists());
        assert!(!target_dir.join("evil.sh").exists());

        // The staging directory of the installation is gone.
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_skips_many_entries_colliding_with_the_staging_dir() {
        const COLLISION_COUNT: usize = 500;

        let dir = tempdir().expect("Failed to create tempdir");

        // A hostile archive carries a lot of entries that collide with the
        // staging directory. They are skipped, the installation still
        // succeeds.
        let file =
            fs::File::create(dir.path().join("toolchain.zip")).expect("Failed to create zip");
        let mut writer = ZipWriter::new(file);
        let options = SimpleFileOptions::default();

        writer
            .start_file("bin/rustc", options)
            .expect("Failed to start file in zip");
        writer
            .write_all(b"#!/bin/sh\necho rustc 1.85.0\n")
            .expect("Failed to write to zip");

        for index in 0..COLLISION_COUNT {
            let name = format!(".rustdroid-staging-4242-{index}/evil.sh");
            writer
                .start_file(name, options)
                .expect("Failed to start file in zip");
            writer
                .write_all(b"echo pwned\n")
                .expect("Failed to write to zip");
        }

        writer.finish().expect("Failed to finish zip");

        let zip_path = dir.path().join("toolchain.zip");
        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let info = unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("The installation should skip the colliding entries");

        // The harmless entry is installed.
        assert!(info.is_installed());
        assert!(target_dir.join("bin/rustc").exists());

        // None of the colliding entries was written into the target
        // directory.
        assert!(!target_dir.join(".rustdroid-staging-4242-0").exists());
        assert!(!target_dir.join("evil.sh").exists());
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_removes_stale_staging_dirs() {
        let dir = tempdir().expect("Failed to create tempdir");
        let target_dir = dir.path().join("toolchain");

        // The leftover of an installation that was killed.
        let stale = target_dir.join(".rustdroid-staging-999999-0");
        fs::create_dir_all(&stale).expect("Failed to create stale staging dir");
        fs::write(stale.join("junk.bin"), "junk\n").expect("Failed to write file");

        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );

        let digest = digest_of(&zip_path);
        unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("Failed to install toolchain from file");

        // The stale staging directory is swept, it would inflate the reported
        // disk usage of the toolchain forever.
        assert!(!stale.exists());
        assert!(leftover_staging_dirs(&target_dir).is_empty());
        assert!(target_dir.join("bin/rustc").exists());
    }

    #[test]
    fn test_unpack_toolchain_archive_continues_when_a_stale_staging_dir_cannot_be_removed() {
        let dir = tempdir().expect("Failed to create tempdir");
        let target_dir = dir.path().join("toolchain");

        // The leftover of an installation that was killed.
        let stale = target_dir.join(".rustdroid-staging-999999-0");
        fs::create_dir_all(&stale).expect("Failed to create stale staging dir");
        fs::write(stale.join("junk.bin"), "junk\n").expect("Failed to write file");

        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );

        let digest = digest_of(&zip_path);

        // The leftover cannot be removed.
        let _removal_failure = StaleDirRemovalGuard::new();

        let info = unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
            .expect("A stale staging dir must not block the installation");

        // The installation succeeded.
        assert!(info.is_installed());
        assert!(target_dir.join("bin/rustc").exists());

        // The leftover is still there, it could not be removed.
        assert!(stale.exists());
        assert!(stale.join("junk.bin").exists());

        // The staging directory of the installation itself is gone.
        let staging_dirs = leftover_staging_dirs(&target_dir);
        assert_eq!(
            staging_dirs,
            vec![stale],
            "Only the leftover must be left behind: {staging_dirs:?}"
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_unpack_toolchain_archive_keeps_the_staging_dir_when_the_merge_fails() {
        use std::os::unix::fs::PermissionsExt;

        // `root` bypasses the permission bits of the file system: the
        // read-only target directory would still be writable and the merge
        // would not fail. The behaviour cannot be observed as `root`, the
        // test is skipped there.
        if effective_uid() == Some(0) {
            eprintln!(
                "Skipping the test: the permissions of the file system are not enforced for root"
            );
            return;
        }

        let dir = tempdir().expect("Failed to create tempdir");
        let target_dir = dir.path().join("toolchain");

        // The `bin` directory of the target cannot be written, so the merge
        // of the staged files fails. The test therefore needs a user whose
        // file permissions are enforced.
        fs::create_dir_all(target_dir.join("bin")).expect("Failed to create target dir");
        fs::set_permissions(target_dir.join("bin"), fs::Permissions::from_mode(0o555))
            .expect("Failed to change the permissions of the target dir");

        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n")],
        );

        let digest = digest_of(&zip_path);
        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("The merge should fail on the read-only target dir");

        // The staging directory is kept: the files that were not merged yet
        // are not lost.
        let staging_dirs = leftover_staging_dirs(&target_dir);
        assert_eq!(
            staging_dirs.len(),
            1,
            "The staging directory has to be kept: {staging_dirs:?}"
        );
        let staging_dir = &staging_dirs[0];

        // The error names the staging directory, so that the files can be
        // recovered manually.
        assert!(
            error.to_string().contains("Failed to merge"),
            "The error has to report the failed merge: {error}"
        );
        assert!(
            error
                .to_string()
                .contains(staging_dir.to_string_lossy().as_ref()),
            "The error has to name the staging directory: {error}"
        );

        // The file that was not merged is still in the staging directory.
        assert!(staging_dir.join("bin/rustc").exists());
        assert!(!target_dir.join("bin/rustc").exists());

        // Restore the permissions so that the temporary directory can be
        // cleaned up.
        fs::set_permissions(target_dir.join("bin"), fs::Permissions::from_mode(0o755))
            .expect("Failed to restore the permissions of the target dir");
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_too_many_entries() {
        let dir = tempdir().expect("Failed to create tempdir");

        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n"),
                ("bin/cargo", "#!/bin/sh\necho cargo 1.85.0\n"),
                ("bin/rustup", "#!/bin/sh\necho rustup 1.85.0\n"),
                ("bin/clippy", "#!/bin/sh\necho clippy 1.85.0\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        // The archive has more entries than the limit of the test.
        let error = unpack_toolchain_archive_with_limits(
            &zip_path,
            &target_dir_str(&target_dir),
            Some(&digest),
            ArchiveLimits::for_test(3, 1024 * 1024),
        )
        .expect_err("The installation should fail on too many entries");

        assert!(
            error.to_string().contains("entries"),
            "The error has to mention the number of entries: {error}"
        );
        // Nothing is written into the target directory.
        assert!(
            dir_entries(&target_dir).is_empty(),
            "The target directory has to stay empty: {:?}",
            dir_entries(&target_dir)
        );
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_an_oversized_archive() {
        let dir = tempdir().expect("Failed to create tempdir");

        let payload: Vec<u8> = (0..4096)
            .map(|index| u8::try_from(index % 251).expect("the remainder is below 251"))
            .collect();
        let zip_path = write_zip_archive_bytes(
            &dir.path().join("toolchain.zip"),
            &[("bin/huge.bin", &payload)],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        // The archive expands beyond the limit of the test.
        let error = unpack_toolchain_archive_with_limits(
            &zip_path,
            &target_dir_str(&target_dir),
            Some(&digest),
            ArchiveLimits::for_test(1024, 1024),
        )
        .expect_err("The installation should fail on an oversized archive");

        assert!(
            error.to_string().contains("size"),
            "The error has to mention the uncompressed size: {error}"
        );
        // The oversized entry is not written.
        assert!(!target_dir.join("bin/huge.bin").exists());
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_rejects_an_absolute_entry_path() {
        let dir = tempdir().expect("Failed to create tempdir");

        // An absolute entry name would replace the target directory of the
        // entry, because `Path::join` ignores its base for an absolute path.
        let escaped = dir.path().join("escaped.txt");
        let escaped_name = escaped.to_string_lossy().to_string();

        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n"),
                (escaped_name.as_str(), "pwned\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("The installation should fail on an absolute entry path");

        assert!(
            error.to_string().contains("absolute path"),
            "The error has to mention the absolute path: {error}"
        );
        // The file is not written outside of the target directory.
        assert!(!escaped.exists());
        assert!(!target_dir.join("escaped.txt").exists());
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    #[cfg(windows)]
    fn test_unpack_toolchain_archive_rejects_a_rooted_entry_path() {
        let dir = tempdir().expect("Failed to create tempdir");

        // On Windows a rooted path is not absolute, it is resolved against
        // the drive of the current directory.
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[("\\escaped.txt", "pwned\n")],
        );

        let digest = digest_of(&zip_path);
        let target_dir = dir.path().join("toolchain");

        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("The installation should fail on a rooted entry path");

        assert!(
            error.to_string().contains("rooted path"),
            "The error has to mention the rooted path: {error}"
        );
        assert!(!target_dir.join("escaped.txt").exists());
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }

    #[test]
    fn test_unpack_toolchain_archive_keeps_the_installed_toolchain_on_failure() {
        let dir = tempdir().expect("Failed to create tempdir");
        let target_dir = dir.path().join("toolchain");

        // A toolchain is already installed.
        fs::create_dir_all(target_dir.join("bin")).expect("Failed to create target dir");
        fs::write(target_dir.join("bin/cargo"), "old cargo\n").expect("Failed to write file");
        fs::write(target_dir.join("keep.txt"), "keep me\n").expect("Failed to write file");

        // The first entry is harmless, the second one escapes the target.
        let zip_path = write_zip_archive(
            &dir.path().join("toolchain.zip"),
            &[
                ("bin/rustc", "#!/bin/sh\necho rustc 1.85.0\n"),
                ("../evil.sh", "echo pwned\n"),
            ],
        );

        let digest = digest_of(&zip_path);
        let error =
            unpack_toolchain_archive(&zip_path, &target_dir_str(&target_dir), Some(&digest))
                .expect_err("The installation should fail on the unsafe entry");

        assert!(
            error
                .to_string()
                .contains("Refusing to extract toolchain entry")
        );
        // The installed toolchain survives the failed installation.
        assert_eq!(
            fs::read_to_string(target_dir.join("bin/cargo")).expect("Failed to read file"),
            "old cargo\n"
        );
        assert_eq!(
            fs::read_to_string(target_dir.join("keep.txt")).expect("Failed to read file"),
            "keep me\n"
        );
        // The malicious entry is not written.
        assert!(!dir.path().join("evil.sh").exists());
        // The staging directory of the failed installation is gone.
        assert!(leftover_staging_dirs(&target_dir).is_empty());
    }
}
