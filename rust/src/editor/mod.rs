pub mod fs_ops;
pub mod hex_reader;
pub mod markdown_toc;
pub mod models;
pub mod run_config;
pub mod workspace;

pub use {fs_ops::*, hex_reader::*, markdown_toc::*, models::*, run_config::*, workspace::*};

#[cfg(test)]
mod tests {
    use {super::*, std::fs, tempfile::tempdir};

    #[test]
    fn test_detect_language() {
        assert_eq!(detect_language("main.rs"), "rust");
        assert_eq!(detect_language("Cargo.toml"), "toml");
        assert_eq!(detect_language("README.md"), "markdown");
        assert_eq!(detect_language("config.json"), "json");
        assert_eq!(detect_language("script.sh"), "shell");
        assert_eq!(detect_language("style.css"), "css");
        assert_eq!(detect_language("index.html"), "html");
        assert_eq!(detect_language("unknown.xyz"), "plaintext");
    }

    #[test]
    fn test_file_crud_operations() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();

        let file_path = root.join("src").join("main.rs");
        create_file(&file_path).unwrap();
        assert!(file_path.exists());

        write_file(&file_path, "fn main() {}").unwrap();
        let read = read_file(&file_path).unwrap();
        assert_eq!(read, "fn main() {}");

        let renamed_path = root.join("src").join("lib.rs");
        rename_path(&file_path, &renamed_path).unwrap();
        assert!(!file_path.exists());
        assert!(renamed_path.exists());

        delete_path(&renamed_path).unwrap();
        assert!(!renamed_path.exists());
    }

    #[test]
    fn test_list_dir_tree() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();

        fs::create_dir_all(root.join("src")).unwrap();
        fs::write(root.join("Cargo.toml"), "[package]").unwrap();
        fs::write(root.join("src").join("main.rs"), "fn main() {}").unwrap();
        fs::create_dir_all(root.join("target").join("debug")).unwrap();

        let tree = list_dir_tree(root, 0, 3).unwrap();
        // target should be ignored
        assert!(!tree.iter().any(|e| e.name == "target"));

        // src should be first because it is a directory
        assert_eq!(tree[0].name, "src");
        let FileEntryKind::Dir {
            children: src_children,
        } = &tree[0].kind
        else {
            panic!("expected src to be a directory");
        };
        assert_eq!(src_children.len(), 1);
        assert_eq!(src_children[0].name, "main.rs");
        assert!(matches!(
            &src_children[0].kind,
            FileEntryKind::File { extension: Some(ext), .. } if ext == "rs"
        ));

        // Cargo.toml file
        assert_eq!(tree[1].name, "Cargo.toml");
        assert!(matches!(tree[1].kind, FileEntryKind::File { .. }));
    }
}
