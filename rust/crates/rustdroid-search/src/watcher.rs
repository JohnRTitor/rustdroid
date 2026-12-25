//! The debounced file system watcher of a project.
//!
//! `notify` reports the raw events of the platform watcher (`inotify` on
//! Android). A single save produces a burst of events, so they are debounced
//! by `notify-debouncer-full` and merged per kind before they are handed to
//! the app: one event per kind and burst, with the affected paths.

use std::{
    collections::{BTreeMap, BTreeSet},
    path::{Component, Path},
    time::Duration,
};

use {
    notify::{Event, EventKind, RecommendedWatcher, RecursiveMode, event::ModifyKind},
    notify_debouncer_full::{
        DebounceEventResult, DebouncedEvent, Debouncer, RecommendedCache, new_debouncer,
    },
    tokio::sync::mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel},
    tokio_util::sync::CancellationToken,
};

use super::{ALWAYS_SKIPPED_DIRS, FsEvent, FsEventKind, SearchError};

/// How long the watcher waits for the burst of a change to settle.
pub const DEBOUNCE: Duration = Duration::from_millis(250);

/// A running watcher.
///
/// The watcher stops when the session is dropped: the `Debouncer` field stops
/// the platform watch in its own drop (its worker thread exits on the next
/// tick). A custom `Drop` impl would only duplicate that, so there is
/// deliberately none.
pub struct WatchSession {
    // The debouncer is never read: keeping it alive keeps the watch running.
    _debouncer: Debouncer<RecommendedWatcher, RecommendedCache>,
    events: UnboundedReceiver<FsEvent>,
}

impl WatchSession {
    /// The next event, `None` when the watcher stopped.
    pub async fn next_event(&mut self) -> Option<FsEvent> {
        self.events.recv().await
    }

    /// Forwards the events until [stop] is cancelled, [`on_event`] returns
    /// `false` or the watcher stops.
    ///
    /// The cancellation is selected first: stopping a watch never waits for
    /// the next file event.
    pub async fn forward_until(
        &mut self,
        stop: &CancellationToken,
        on_event: &mut (dyn FnMut(FsEvent) -> bool + Send),
    ) {
        loop {
            tokio::select! {
                biased;
                () = stop.cancelled() => break,
                event = self.next_event() => match event {
                    Some(event) => {
                        if !on_event(event) {
                            break;
                        }
                    }
                    None => break,
                }
            }
        }
    }
}

/// Starts watching the project at `root` recursively.
///
/// # Errors
///
/// Returns an error when `root` is not a directory or when the platform
/// watcher cannot be started.
pub fn start_watching(root: &str) -> Result<WatchSession, SearchError> {
    let root_path = Path::new(root);
    if !root_path.is_dir() {
        return Err(SearchError::NotADirectory {
            path: root.to_string(),
        });
    }
    // notify 9 reports event paths in the form of the watched path, so the
    // root is made absolute to keep the paths handed to the app absolute
    // even when the caller passes a relative path.
    let root_path = std::path::absolute(root_path).map_err(|error| SearchError::Watch {
        message: error.to_string(),
    })?;

    let (event_tx, event_rx) = unbounded_channel();
    let root_owned = root_path.clone();
    let mut debouncer = new_debouncer(DEBOUNCE, None, move |result: DebounceEventResult| {
        // A watcher error is transient: the next event is still
        // delivered.
        if let Ok(events) = result {
            forward_events(&root_owned, &events, &event_tx);
        }
    })
    .map_err(|error| SearchError::Watch {
        message: error.to_string(),
    })?;
    debouncer
        .watch(root_path, RecursiveMode::Recursive)
        .map_err(|error| SearchError::Watch {
            message: error.to_string(),
        })?;

    Ok(WatchSession {
        _debouncer: debouncer,
        events: event_rx,
    })
}

/// Merges the debounced events per kind and forwards them.
fn forward_events(root: &Path, events: &[DebouncedEvent], out: &UnboundedSender<FsEvent>) {
    let mut grouped: BTreeMap<FsEventKind, BTreeSet<String>> = BTreeMap::new();
    for debounced in events {
        if let Some((kind, paths)) = map_event(&debounced.event, root) {
            grouped.entry(kind).or_default().extend(paths);
        }
    }

    for (kind, paths) in grouped {
        let event = FsEvent {
            kind,
            paths: paths.into_iter().collect(),
        };
        if out.send(event).is_err() {
            return;
        }
    }
}

/// The event a raw event is reported as, `None` when it is noise or when it
/// only touches skipped directories.
fn map_event(event: &Event, root: &Path) -> Option<(FsEventKind, Vec<String>)> {
    let kind = match &event.kind {
        EventKind::Create(_) => FsEventKind::Created,
        EventKind::Remove(_) => FsEventKind::Removed,
        EventKind::Modify(ModifyKind::Name(_)) => FsEventKind::Renamed,
        EventKind::Modify(_) => FsEventKind::Modified,
        // Reads, metadata probes and platform specific events are noise.
        EventKind::Access(_) | EventKind::Any | EventKind::Other => return None,
    };
    let paths: Vec<String> = event
        .paths
        .iter()
        .filter(|path| !is_skipped(path, root))
        .map(|path| path.to_string_lossy().into_owned())
        .collect();
    if paths.is_empty() {
        return None;
    }
    Some((kind, paths))
}

/// Whether [path] lies in one of the directories the IDE never watches.
///
/// Only the directories on the way to [path] are checked: a regular file that
/// happens to be named `build` or `target` is a normal project file.
fn is_skipped(path: &Path, root: &Path) -> bool {
    let relative = path.strip_prefix(root).unwrap_or(path);
    let Some(parent) = relative.parent() else {
        return false;
    };
    parent.components().any(|component| match component {
        Component::Normal(name) => ALWAYS_SKIPPED_DIRS
            .iter()
            .any(|skipped| name == std::ffi::OsStr::new(skipped)),
        _ => false,
    })
}

#[cfg(test)]
mod tests {
    use {super::*, notify::event::EventAttributes, std::fs};

    #[tokio::test]
    async fn test_reports_a_created_file() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let mut session = start_watching(&dir.path().to_string_lossy()).expect("the watcher");

        fs::write(dir.path().join("new_file.rs"), "fn main() {}").expect("the file");

        let event = tokio::time::timeout(Duration::from_secs(10), session.next_event())
            .await
            .expect("an event in time")
            .expect("an event");
        assert!(
            matches!(event.kind, FsEventKind::Created | FsEventKind::Modified),
            "unexpected kind: {:?}",
            event.kind
        );
        assert!(
            event.paths.iter().any(|path| path.ends_with("new_file.rs")),
            "unexpected paths: {:?}",
            event.paths
        );
    }

    #[tokio::test]
    async fn test_a_relative_root_reports_absolute_paths() {
        let cwd = std::env::current_dir().expect("the working directory");
        let dir = tempfile::tempdir_in(&cwd).expect("a temporary directory");
        let relative = dir.path().strip_prefix(&cwd).expect("a relative path");
        let mut session = start_watching(&relative.to_string_lossy()).expect("the watcher");

        fs::write(dir.path().join("relative.rs"), "fn main() {}").expect("the file");

        let event = tokio::time::timeout(Duration::from_secs(10), session.next_event())
            .await
            .expect("an event in time")
            .expect("an event");
        assert!(
            event.paths.iter().all(|path| Path::new(path).is_absolute()),
            "unexpected paths: {:?}",
            event.paths
        );
        assert!(
            event.paths.iter().any(|path| path.ends_with("relative.rs")),
            "unexpected paths: {:?}",
            event.paths
        );
    }

    #[tokio::test]
    async fn test_merges_the_burst_of_one_change() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let mut session = start_watching(&dir.path().to_string_lossy()).expect("the watcher");

        let file = dir.path().join("burst.rs");
        let other = dir.path().join("other.rs");
        for content in ["one", "two", "three"] {
            fs::write(&file, content).expect("the file");
            fs::write(&other, content).expect("the file");
        }

        // Collect the events of the burst. The writes produce at most one
        // event per kind (creation and modification), not one per raw event.
        let mut events = Vec::new();
        while let Ok(Some(event)) =
            tokio::time::timeout(Duration::from_millis(500), session.next_event()).await
        {
            events.push(event);
        }

        assert!(!events.is_empty(), "the burst must be reported");
        let kinds: BTreeSet<FsEventKind> = events.iter().map(|event| event.kind).collect();
        assert!(
            kinds.len() <= 2,
            "the burst is grouped by kind, got {kinds:?}"
        );
        assert!(
            events.len() <= 2 * kinds.len(),
            "the raw events are merged, got {} events for {kinds:?}",
            events.len()
        );
        for event in &events {
            let unique: BTreeSet<&String> = event.paths.iter().collect();
            assert_eq!(unique.len(), event.paths.len(), "no duplicate paths");
        }
        // The events of the burst name both changed files.
        let named: BTreeSet<&str> = events
            .iter()
            .flat_map(|event| event.paths.iter().map(String::as_str))
            .collect();
        assert!(
            named.iter().any(|path| path.ends_with("burst.rs")),
            "the burst must name the first file: {named:?}"
        );
        assert!(
            named.iter().any(|path| path.ends_with("other.rs")),
            "the burst must name the second file: {named:?}"
        );
    }

    #[tokio::test]
    async fn test_skips_the_build_directories() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let target = dir.path().join("target/debug");
        fs::create_dir_all(&target).expect("the directory");
        let mut session = start_watching(&dir.path().to_string_lossy()).expect("the watcher");

        fs::write(target.join("artifact"), "binary").expect("the file");

        // Only events of the build output arrive, and they are filtered.
        assert!(
            tokio::time::timeout(Duration::from_millis(800), session.next_event())
                .await
                .is_err(),
            "the build output must not be reported"
        );
    }

    #[tokio::test]
    async fn test_a_cancelled_watch_ends_without_waiting_for_an_event() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let mut session = start_watching(&dir.path().to_string_lossy()).expect("the watcher");
        let stop = CancellationToken::new();
        stop.cancel();
        let mut events = Vec::new();

        tokio::time::timeout(
            Duration::from_millis(500),
            session.forward_until(&stop, &mut |event| {
                events.push(event);
                true
            }),
        )
        .await
        .expect("a cancelled watch ends immediately");

        assert!(events.is_empty(), "no event is delivered after the stop");
    }

    #[test]
    fn test_a_missing_root_is_an_error() {
        let result = start_watching("/definitely/not/here");

        assert!(matches!(result, Err(SearchError::NotADirectory { .. })));
    }

    #[test]
    fn test_maps_the_raw_event_kinds() {
        let root = Path::new("/project");
        let event = Event {
            kind: EventKind::Remove(notify::event::RemoveKind::File),
            paths: vec![Path::new("/project/src/x.rs").to_path_buf()],
            attrs: EventAttributes::default(),
        };
        assert_eq!(
            map_event(&event, root),
            Some((FsEventKind::Removed, vec!["/project/src/x.rs".to_string()]))
        );

        let event = Event {
            kind: EventKind::Access(notify::event::AccessKind::Read),
            paths: vec![Path::new("/project/src/x.rs").to_path_buf()],
            attrs: EventAttributes::default(),
        };
        assert_eq!(map_event(&event, root), None);
    }

    #[test]
    fn test_a_rename_is_mapped_to_the_renamed_kind() {
        let root = Path::new("/project");
        let event = Event {
            kind: EventKind::Modify(ModifyKind::Name(notify::event::RenameMode::Both)),
            paths: vec![
                Path::new("/project/src/old.rs").to_path_buf(),
                Path::new("/project/src/new.rs").to_path_buf(),
            ],
            attrs: EventAttributes::default(),
        };

        assert_eq!(
            map_event(&event, root),
            Some((
                FsEventKind::Renamed,
                vec![
                    "/project/src/old.rs".to_string(),
                    "/project/src/new.rs".to_string()
                ]
            ))
        );
    }

    #[test]
    fn test_an_event_inside_the_build_output_is_dropped() {
        let root = Path::new("/project");
        let event = Event {
            kind: EventKind::Modify(ModifyKind::Data(notify::event::DataChange::Any)),
            paths: vec![Path::new("/project/target/debug/app").to_path_buf()],
            attrs: EventAttributes::default(),
        };

        assert_eq!(map_event(&event, root), None);
    }
}
