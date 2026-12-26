//! Central `redb`-backed store for per-project IDE state.
//!
//! All project metadata, editor workspace sessions, and run configurations
//! live in a single database file under `<support_dir>/project_state.redb`
//! instead of writing `.rustdroid/*.json` files into every project tree.

use std::{
    fs,
    path::{Path, PathBuf},
    sync::Arc,
};

use {
    parking_lot::Mutex,
    redb::{Database, ReadableDatabase, ReadableTableMetadata, TableDefinition},
    thiserror::Error,
};

/// Persisted editor sessions (`WorkspaceState` JSON bytes), keyed by normalized project path.
pub const TABLE_WORKSPACE: TableDefinition<&str, &[u8]> = TableDefinition::new("workspace_state");

/// Persisted project library metadata (`ProjectMetadata` JSON bytes), keyed by normalized project path.
pub const TABLE_METADATA: TableDefinition<&str, &[u8]> = TableDefinition::new("project_metadata");

/// Persisted run configurations (`RunConfig` JSON bytes), keyed by normalized project path.
pub const TABLE_RUN_CONFIG: TableDefinition<&str, &[u8]> = TableDefinition::new("run_config");

/// Errors produced by the central project state store.
#[derive(Debug, Error)]
pub enum StoreError {
    /// Runtime paths were not initialized and no test override was installed.
    #[error("The runtime paths were not initialized")]
    RuntimeNotInitialized,
    /// Creating the parent directory or accessing the database path failed.
    #[error("The project state database path could not be prepared: {0}")]
    Io(#[from] std::io::Error),
    /// Opening or creating the `redb` database failed.
    #[error("The project state database could not be opened: {0}")]
    Database(#[from] redb::DatabaseError),
    /// Starting a read or write transaction failed.
    #[error("The project state transaction failed: {0}")]
    Transaction(#[from] redb::TransactionError),
    /// Opening a table failed.
    #[error("The project state table could not be opened: {0}")]
    Table(#[from] redb::TableError),
    /// Reading or modifying a table entry failed.
    #[error("The project state storage operation failed: {0}")]
    Storage(#[from] redb::StorageError),
    /// Committing a write transaction failed.
    #[error("The project state transaction could not be committed: {0}")]
    Commit(#[from] redb::CommitError),
}

/// Optional database path override used by isolated tests.
static DB_PATH_OVERRIDE: Mutex<Option<PathBuf>> = Mutex::new(None);

/// Cached single `redb::Database` handle per process (`redb` takes an exclusive file lock).
static GLOBAL_STORE: Mutex<Option<(PathBuf, Arc<ProjectStateStore>)>> = Mutex::new(None);

/// Normalizes a project directory path into a stable database key.
///
/// Resolves symlinks for the existing prefix so equivalent paths (such as
/// trailing slashes or symlinked Android storage roots) map to the same entry.
#[must_use]
pub fn normalize_project_key(project_dir: &Path) -> String {
    let resolved = rustdroid_runtime::paths::resolve_existing_prefix(project_dir)
        .unwrap_or_else(|| project_dir.to_path_buf());
    resolved.to_string_lossy().into_owned()
}

/// Returns the active process-wide [`ProjectStateStore`], opening it lazily on first use.
///
/// # Errors
///
/// Returns [`StoreError::RuntimeNotInitialized`] when runtime paths have not
/// been installed (and no override is active), or an error if the database
/// file cannot be created or opened.
pub fn global_store() -> Result<Arc<ProjectStateStore>, StoreError> {
    let path = resolved_db_path().ok_or(StoreError::RuntimeNotInitialized)?;
    let mut cache = GLOBAL_STORE.lock();
    if let Some((cached_path, store)) = cache.as_ref()
        && cached_path == &path
    {
        return Ok(Arc::clone(store));
    }

    let store = Arc::new(ProjectStateStore::open(&path)?);
    *cache = Some((path, Arc::clone(&store)));
    Ok(store)
}

fn resolved_db_path() -> Option<PathBuf> {
    if let Some(overridden) = DB_PATH_OVERRIDE.lock().clone() {
        return Some(overridden);
    }
    rustdroid_runtime::paths::project_state_db_path()
}

/// Thread-safe handle to the single `redb` database holding all project state.
#[derive(Debug)]
pub struct ProjectStateStore {
    db: Database,
}

impl ProjectStateStore {
    /// Opens or creates the database at `path` and ensures all tables exist.
    ///
    /// # Errors
    ///
    /// Returns an error when the parent directory cannot be created, the
    /// database cannot be opened, or initial table creation fails.
    pub fn open(path: &Path) -> Result<Self, StoreError> {
        if let Some(parent) = path.parent()
            && !parent.as_os_str().is_empty()
        {
            fs::create_dir_all(parent)?;
        }
        let db = Database::create(path)?;
        let write_txn = db.begin_write()?;
        {
            let _ = write_txn.open_table(TABLE_WORKSPACE)?;
            let _ = write_txn.open_table(TABLE_METADATA)?;
            let _ = write_txn.open_table(TABLE_RUN_CONFIG)?;
        }
        write_txn.commit()?;
        Ok(Self { db })
    }

    /// Reads the raw bytes stored under `key` in `table`, if present.
    ///
    /// # Errors
    ///
    /// Returns an error when the read transaction or table lookup fails.
    pub fn get_bytes(
        &self,
        table: TableDefinition<&str, &[u8]>,
        key: &str,
    ) -> Result<Option<Vec<u8>>, StoreError> {
        let read_txn = self.db.begin_read()?;
        let opened = read_txn.open_table(table)?;
        let Some(value) = opened.get_owned(key)? else {
            return Ok(None);
        };
        Ok(Some(value.value().to_vec()))
    }

    /// Stores `value` under `key` in `table` only when missing or different.
    ///
    /// Checks the current bytes inside a lock-free MVCC read transaction first
    /// so unchanged saves never open a write transaction or trigger `fsync`.
    /// Returns `Ok(true)` when a write occurred and `Ok(false)` when skipped.
    ///
    /// # Errors
    ///
    /// Returns an error when reading, writing, or committing fails.
    pub fn put_if_changed(
        &self,
        table: TableDefinition<&str, &[u8]>,
        key: &str,
        value: &[u8],
    ) -> Result<bool, StoreError> {
        {
            let read_txn = self.db.begin_read()?;
            let opened = read_txn.open_table(table)?;
            if let Some(existing) = opened.get_owned(key)?
                && existing.value() == value
            {
                return Ok(false);
            }
        }

        let write_txn = self.db.begin_write()?;
        {
            let mut opened = write_txn.open_table(table)?;
            opened.insert(key, value)?;
        }
        write_txn.commit()?;
        Ok(true)
    }

    /// Removes `key` from `table` only if it currently exists.
    ///
    /// Returns `Ok(true)` when an entry was removed and `Ok(false)` when absent.
    ///
    /// # Errors
    ///
    /// Returns an error when reading, writing, or committing fails.
    pub fn delete_if_present(
        &self,
        table: TableDefinition<&str, &[u8]>,
        key: &str,
    ) -> Result<bool, StoreError> {
        {
            let read_txn = self.db.begin_read()?;
            let opened = read_txn.open_table(table)?;
            if opened.get_owned(key)?.is_none() {
                return Ok(false);
            }
        }

        let write_txn = self.db.begin_write()?;
        let removed = {
            let mut opened = write_txn.open_table(table)?;
            opened.remove(key)?.is_some()
        };
        write_txn.commit()?;
        Ok(removed)
    }

    /// Removes every entry from `table` in one atomic write transaction.
    ///
    /// Returns the number of entries removed (`0` without opening a write
    /// transaction when the table is already empty).
    ///
    /// # Errors
    ///
    /// Returns an error when reading, clearing, or committing fails.
    pub fn clear_table(&self, table: TableDefinition<&str, &[u8]>) -> Result<u64, StoreError> {
        {
            let read_txn = self.db.begin_read()?;
            let opened = read_txn.open_table(table)?;
            if opened.len()? == 0 {
                return Ok(0);
            }
        }

        let write_txn = self.db.begin_write()?;
        let removed = {
            let mut opened = write_txn.open_table(table)?;
            let count = opened.len()?;
            opened.retain(|_, _| false)?;
            count
        };
        write_txn.commit()?;
        Ok(removed)
    }

    /// Removes a project's entries from all three tables in one atomic write
    /// transaction.
    ///
    /// Returns `Ok(true)` when at least one record was removed.
    ///
    /// # Errors
    ///
    /// Returns an error when reading, writing, or committing fails.
    pub fn remove_project_by_key(&self, key: &str) -> Result<bool, StoreError> {
        {
            let read_txn = self.db.begin_read()?;
            let has_workspace = read_txn
                .open_table(TABLE_WORKSPACE)?
                .get_owned(key)?
                .is_some();
            let has_metadata = read_txn
                .open_table(TABLE_METADATA)?
                .get_owned(key)?
                .is_some();
            let has_run_config = read_txn
                .open_table(TABLE_RUN_CONFIG)?
                .get_owned(key)?
                .is_some();
            if !has_workspace && !has_metadata && !has_run_config {
                return Ok(false);
            }
        }

        let write_txn = self.db.begin_write()?;
        let removed = {
            let mut workspace = write_txn.open_table(TABLE_WORKSPACE)?;
            let mut metadata = write_txn.open_table(TABLE_METADATA)?;
            let mut run_config = write_txn.open_table(TABLE_RUN_CONFIG)?;
            let r1 = workspace.remove(key)?.is_some();
            let r2 = metadata.remove(key)?.is_some();
            let r3 = run_config.remove(key)?.is_some();
            r1 || r2 || r3
        };
        write_txn.commit()?;
        Ok(removed)
    }
}

/// Test-only helpers that serialize and redirect the process-wide store to a
/// temporary database file.
#[cfg(any(test, feature = "test-support"))]
pub mod test_support {
    use super::{DB_PATH_OVERRIDE, GLOBAL_STORE, Mutex, PathBuf};

    /// Serializes tests that redirect the global project state database.
    static TEST_STORE_LOCK: Mutex<()> = Mutex::new(());

    /// Guard that holds [`TEST_STORE_LOCK`] and restores the global store on drop.
    pub struct TestStoreGuard {
        _lock: parking_lot::MutexGuard<'static, ()>,
        previous: Option<PathBuf>,
    }

    impl Drop for TestStoreGuard {
        fn drop(&mut self) {
            *DB_PATH_OVERRIDE.lock() = self.previous.take();
            *GLOBAL_STORE.lock() = None;
        }
    }

    /// Redirects [`global_store`] to `db_path` until the returned guard drops.
    pub fn override_db_path(db_path: PathBuf) -> TestStoreGuard {
        let lock = TEST_STORE_LOCK.lock();
        let previous = DB_PATH_OVERRIDE.lock().replace(db_path);
        *GLOBAL_STORE.lock() = None;
        TestStoreGuard {
            _lock: lock,
            previous,
        }
    }
}

#[cfg(test)]
mod tests {
    use {super::*, tempfile::tempdir};

    #[test]
    fn test_put_if_changed_skips_identical_writes() {
        let tmp = tempdir().unwrap();
        let store = ProjectStateStore::open(&tmp.path().join("project_state.redb")).unwrap();

        assert!(
            store
                .put_if_changed(TABLE_WORKSPACE, "/p1", b"abc")
                .unwrap()
        );
        assert!(
            !store
                .put_if_changed(TABLE_WORKSPACE, "/p1", b"abc")
                .unwrap()
        );
        assert!(
            store
                .put_if_changed(TABLE_WORKSPACE, "/p1", b"def")
                .unwrap()
        );
        assert_eq!(
            store.get_bytes(TABLE_WORKSPACE, "/p1").unwrap().as_deref(),
            Some(b"def".as_slice())
        );
    }

    #[test]
    fn test_clear_table_only_clears_target_table() {
        let tmp = tempdir().unwrap();
        let store = ProjectStateStore::open(&tmp.path().join("project_state.redb")).unwrap();

        assert_eq!(store.clear_table(TABLE_WORKSPACE).unwrap(), 0);

        store.put_if_changed(TABLE_WORKSPACE, "/p1", b"w1").unwrap();
        store.put_if_changed(TABLE_WORKSPACE, "/p2", b"w2").unwrap();
        store.put_if_changed(TABLE_METADATA, "/p1", b"m1").unwrap();
        store
            .put_if_changed(TABLE_RUN_CONFIG, "/p1", b"r1")
            .unwrap();

        assert_eq!(store.clear_table(TABLE_WORKSPACE).unwrap(), 2);
        assert_eq!(store.get_bytes(TABLE_WORKSPACE, "/p1").unwrap(), None);
        assert_eq!(store.get_bytes(TABLE_WORKSPACE, "/p2").unwrap(), None);
        assert_eq!(
            store.get_bytes(TABLE_METADATA, "/p1").unwrap().as_deref(),
            Some(b"m1".as_slice())
        );
        assert_eq!(
            store.get_bytes(TABLE_RUN_CONFIG, "/p1").unwrap().as_deref(),
            Some(b"r1".as_slice())
        );
        assert_eq!(store.clear_table(TABLE_WORKSPACE).unwrap(), 0);
    }

    #[test]
    fn test_remove_project_by_key_removes_all_tables_atomically() {
        let tmp = tempdir().unwrap();
        let store = ProjectStateStore::open(&tmp.path().join("project_state.redb")).unwrap();

        assert!(!store.remove_project_by_key("/missing").unwrap());

        store.put_if_changed(TABLE_WORKSPACE, "/p1", b"w1").unwrap();
        store.put_if_changed(TABLE_METADATA, "/p1", b"m1").unwrap();
        store
            .put_if_changed(TABLE_RUN_CONFIG, "/p1", b"r1")
            .unwrap();
        store.put_if_changed(TABLE_WORKSPACE, "/p2", b"w2").unwrap();

        assert!(store.remove_project_by_key("/p1").unwrap());
        assert_eq!(store.get_bytes(TABLE_WORKSPACE, "/p1").unwrap(), None);
        assert_eq!(store.get_bytes(TABLE_METADATA, "/p1").unwrap(), None);
        assert_eq!(store.get_bytes(TABLE_RUN_CONFIG, "/p1").unwrap(), None);
        assert_eq!(
            store.get_bytes(TABLE_WORKSPACE, "/p2").unwrap().as_deref(),
            Some(b"w2".as_slice())
        );
    }

    #[cfg(unix)]
    #[test]
    fn test_normalize_project_key_resolves_symlinks() {
        let tmp = tempdir().unwrap();
        let real = tmp.path().join("real_project");
        fs::create_dir_all(&real).unwrap();
        let link = tmp.path().join("link_project");
        std::os::unix::fs::symlink(&real, &link).unwrap();

        assert_eq!(normalize_project_key(&real), normalize_project_key(&link));
    }
}
