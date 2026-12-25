use std::{
    collections::BTreeMap,
    mem::DropGuard,
    sync::atomic::{AtomicU32, Ordering},
};

use {anyhow::Result, parking_lot::Mutex, tokio_util::sync::CancellationToken};

pub use rustdroid_search::{FsEvent, FsEventKind, FuzzyMatch, MatchLocation, SearchMatch};

use crate::frb_generated::StreamSink;
use rustdroid_search as search;

#[flutter_rust_bridge::frb(mirror(MatchLocation))]
pub enum _MatchLocation {
    File,
    Line { line: u32, column: u32 },
}

#[flutter_rust_bridge::frb(mirror(SearchMatch))]
pub struct _SearchMatch {
    pub path: String,
    pub location: MatchLocation,
    pub line_text: String,
    pub score: Option<u32>,
}

#[flutter_rust_bridge::frb(mirror(FsEventKind))]
pub enum _FsEventKind {
    Created,
    Modified,
    Removed,
    Renamed,
}

#[flutter_rust_bridge::frb(mirror(FsEvent))]
pub struct _FsEvent {
    pub kind: FsEventKind,
    pub paths: Vec<String>,
}

#[flutter_rust_bridge::frb(mirror(FuzzyMatch))]
pub struct _FuzzyMatch {
    pub path: String,
    pub score: u32,
    pub indices: Vec<u32>,
}

/// Lists the files of the project at `root`, relative to it.
///
/// The `.gitignore` rules of the project are respected and at most `limit`
/// files are returned.
///
/// # Errors
///
/// Returns an error when the project cannot be walked.
pub async fn list_project_files(root: String, limit: u32) -> Result<Vec<String>> {
    // The walk of the project is disk work: it runs on the blocking pool.
    Ok(
        tokio::task::spawn_blocking(move || search::list_project_files(&root, limit as usize))
            .await??,
    )
}

/// Ranks `candidates` against `query` with the fuzzy matcher of Quick Open.
///
/// The ranking is a pure in-memory computation of a few milliseconds, so it
/// runs synchronously on the calling thread instead of paying for an async
/// round trip on every keystroke.
#[flutter_rust_bridge::frb(sync)]
pub fn fuzzy_rank_files(candidates: Vec<String>, query: String, limit: u32) -> Vec<FuzzyMatch> {
    search::fuzzy_rank_files(candidates, &query, limit as usize)
}

/// Searches `query` in the files of the project at `root`.
///
/// Each matching line is reported with its 1-based line and column; at most
/// `limit` matches are returned.
///
/// # Errors
///
/// Returns an error when `root` is not a directory or the query cannot be
/// compiled.
pub async fn grep_project(
    root: String,
    query: String,
    case_sensitive: bool,
    limit: u32,
) -> Result<Vec<SearchMatch>> {
    // The regex search walks the project and reads every candidate file: it
    // runs on the blocking pool.
    Ok(tokio::task::spawn_blocking(move || {
        search::grep_project(&root, &query, case_sensitive, limit as usize)
    })
    .await??)
}

/// The stop tokens of the running project watchers, by watch id.
static WATCH_STOPS: Mutex<BTreeMap<u32, CancellationToken>> = Mutex::new(BTreeMap::new());

/// The next watch id.
static NEXT_WATCH_ID: AtomicU32 = AtomicU32::new(1);

/// Registers the cleanup of the watch `id`.
///
/// The returned guard removes the entry on every exit of the watch (also when
/// the task panics): a stale token would keep the watch id alive forever. The
/// ids are never reused, so it can never remove a newer watch's entry.
fn watch_registration(id: u32) -> DropGuard<u32, impl FnOnce(u32)> {
    DropGuard::new(id, |id| {
        WATCH_STOPS.lock().remove(&id);
    })
}

/// Registers a project watcher and returns its id.
///
/// The id belongs to a [`watch_project`] call: the caller passes it to
/// [`stop_project_watch`] when it cancels the event stream. Registering is
/// synchronous, so a watcher can be stopped before its asynchronous
/// [`watch_project`] call even started.
#[flutter_rust_bridge::frb(sync)]
pub fn start_project_watch() -> u32 {
    let id = NEXT_WATCH_ID.fetch_add(1, Ordering::Relaxed);
    let mut stops = WATCH_STOPS.lock();
    stops.insert(id, CancellationToken::new());
    id
}

/// Stops the project watcher `id`.
///
/// The Dart side calls it when it cancels the event stream; the Rust task of
/// the watcher then returns instead of blocking forever.
#[flutter_rust_bridge::frb(sync)]
pub fn stop_project_watch(id: u32) {
    let stop = {
        let mut stops = WATCH_STOPS.lock();
        stops.remove(&id)
    };
    if let Some(stop) = stop {
        stop.cancel();
    }
}

/// Watches the project at `root` and streams the debounced file events.
///
/// The events of one change are merged per kind. The stream ends when the app
/// cancels it (the Dart side calls [`stop_project_watch`] with the id of
/// [`start_project_watch`]) or when the watcher stops.
///
/// # Errors
///
/// This function never returns an error: a watcher error is delivered
/// through the stream.
pub async fn watch_project(id: u32, root: String, sink: StreamSink<FsEvent>) -> Result<()> {
    let stop = {
        let stops = WATCH_STOPS.lock();
        stops.get(&id).cloned()
    };
    // An unknown id was stopped already: the watch ends immediately.
    let Some(stop) = stop else {
        return Ok(());
    };
    // The registry entry is removed on every exit of the watch (also when the
    // task panics): a stale token would keep the watch id alive forever.
    let _watch_guard = watch_registration(id);

    watch_until_stopped(&root, sink, &stop).await;

    Ok(())
}

/// Watches [root] until [stop] is cancelled.
async fn watch_until_stopped(root: &str, sink: StreamSink<FsEvent>, stop: &CancellationToken) {
    let Ok(mut session) = search::start_watching(root).inspect_err(|error| {
        // The error belongs to the returned stream, not to the call: the
        // generated Dart returns the stream and ignores the call result.
        let _ = sink.add_error(error.to_string());
    }) else {
        return;
    };

    let mut on_event = |event: FsEvent| sink.add(event).is_ok();
    session.forward_until(stop, &mut on_event).await;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_a_watch_is_registered_and_stopped_by_id() {
        let first = start_project_watch();
        let second = start_project_watch();
        assert_ne!(first, second);

        let stop = {
            let stops = WATCH_STOPS.lock();
            stops.get(&first).cloned().expect("the first watch")
        };
        assert!(!stop.is_cancelled());

        stop_project_watch(first);
        // The first flag is set and removed, the second watch is untouched.
        assert!(stop.is_cancelled());
        let stops = WATCH_STOPS.lock();
        assert!(!stops.contains_key(&first));
        assert!(stops.contains_key(&second));
        drop(stops);

        stop_project_watch(second);
        // Stopping an unknown id is a no-op.
        stop_project_watch(first);
    }

    #[test]
    fn test_a_stopped_watch_ends_immediately() {
        let id = start_project_watch();
        stop_project_watch(id);

        // The sink cannot be built in a unit test; the entry is gone, so a
        // later watch_project would return right away.
        let stops = WATCH_STOPS.lock();
        assert!(!stops.contains_key(&id));
    }

    #[test]
    fn test_the_watch_registration_is_released_by_its_guard() {
        let id = start_project_watch();
        {
            let _guard = watch_registration(id);
            assert!(WATCH_STOPS.lock().contains_key(&id));
        }
        assert!(!WATCH_STOPS.lock().contains_key(&id));
    }
}
