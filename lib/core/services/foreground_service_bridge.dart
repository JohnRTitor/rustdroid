import 'dart:async';

import '../platform/host_apis.g.dart';
import '../../src/rust/api/background.dart';
import 'app_logger.dart';

final Logger _log = appLogger('core.foreground_service');

/// Starts and stops the Android foreground session.
///
/// The service keeps a Cargo build or a terminal alive while the app is in the
/// background. On the other platforms the channel is missing and the calls
/// are no-ops.
class ForegroundServiceBridge {
  ForegroundServiceBridge._();

  /// The default label of the notification.
  static const String defaultLabel = 'Build or terminal session running';

  /// The tokens of the sessions that need the service.
  ///
  /// A token is returned by [begin] and passed back to [end]: the `end` of a
  /// session that was already stopped by [stopAll] can never stop the service
  /// of a session that started afterwards.
  static final Set<int> _active = <int>{};

  /// The next session token.
  static int _nextToken = 1;

  /// Whether the handler of the notification actions is installed.
  static bool _eventsHandlerInstalled = false;

  static final StreamController<void> _sessionsStoppedController =
      StreamController<void>.broadcast();

  /// Emits whenever the user taps the Stop action on the foreground
  /// notification so live controllers (e.g. terminal tabs) reconcile their UI
  /// state immediately alongside the Rust-side shutdown.
  static Stream<void> get onSessionsStopped =>
      _sessionsStoppedController.stream;

  /// Installs the handler of the notification actions.
  ///
  /// It is called once at startup, before any session: a Stop that arrives
  /// while the app starts must not be lost.
  static void initialize() {
    if (_eventsHandlerInstalled) return;
    _eventsHandlerInstalled = true;
    try {
      ServiceEventsApi.setUp(_ServiceEventsHandler());
    } catch (error) {
      _log.warning('Could not install the notification action handler: $error');
    }
  }

  /// Starts (or updates) the foreground session.
  static Future<void> start({String label = defaultLabel}) async {
    try {
      await ServiceApi().startSession(label);
    } catch (error) {
      _log.warning('Could not start the foreground session: $error');
    }
  }

  /// Stops the foreground session.
  static Future<void> stop() async {
    try {
      await ServiceApi().stopSession();
    } catch (error) {
      _log.warning('Could not stop the foreground session: $error');
    }
  }

  /// Registers a session that must survive a backgrounding.
  ///
  /// Returns the token to pass to [end]. The service runs while at least one
  /// session is registered; overlapping sessions (a build and a terminal) do
  /// not stop each other.
  static Future<int> begin({String label = defaultLabel}) async {
    initialize();
    final int token = _nextToken++;
    _active.add(token);
    await start(
      label: _active.length > 1
          ? '${_active.length} IDE sessions running'
          : label,
    );
    return token;
  }

  /// Releases the session registered with the [token] of [begin].
  static Future<void> end(int? token) async {
    // An end of an unknown or already stopped session is a no-op: it must
    // never stop the service of another session.
    if (token == null || !_active.remove(token)) return;
    if (_active.isEmpty) {
      await stop();
    } else {
      await start(label: '${_active.length} IDE sessions running');
    }
  }

  /// Stops every background session of the IDE.
  ///
  /// Called by the Stop action of the notification: the Rust work is stopped
  /// first, then the registrations are dropped and the service ends. The old
  /// tokens are ignored by [end] afterwards.
  static Future<void> stopAll() async {
    try {
      await stopAllBackgroundWork();
    } catch (error) {
      _log.warning('Could not stop the background work: $error');
    }
    _active.clear();
    _sessionsStoppedController.add(null);
    await stop();
  }
}

/// Handles the actions of the foreground notification.
class _ServiceEventsHandler implements ServiceEventsApi {
  @override
  Future<void> stopSessionsRequested() => ForegroundServiceBridge.stopAll();
}
