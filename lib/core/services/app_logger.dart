import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

/// Re-exported so call sites only need to import this file to declare a
/// [Logger] and use [Level].
export 'package:logging/logging.dart' show Level, Logger;

/// The number of log records kept in memory for diagnostics export.
const int _ringBufferCapacity = 500;

/// The most recent log records, oldest first.
final Queue<LogRecord> _ringBuffer = ListQueue<LogRecord>();

bool _initialized = false;

/// A logger scoped to a subsystem of the app.
///
/// Every logger is a child of `rustdroid`, so the root configuration set by
/// [initAppLogging] applies to all of them:
///
/// ```dart
/// final Logger _log = appLogger('editor.session');
/// _log.warning('Could not save the workspace', error);
/// ```
///
/// Never pass a secret (token, password, key material) as the message or the
/// error: the secrets live in the Android Keystore and only the error *type*
/// belongs in a log.
Logger appLogger(String name) => Logger('rustdroid.$name');

/// The most recent log records, oldest first.
///
/// The buffer is bounded, so it is safe to keep the app running for days. It
/// backs the diagnostics export: it never contains more than
/// [_ringBufferCapacity] records.
List<LogRecord> get appLogSnapshot => List<LogRecord>.unmodifiable(_ringBuffer);

/// Formats [records] (defaults to [appLogSnapshot]) as a plain-text report.
String formatAppLogs([Iterable<LogRecord>? records]) {
  final buffer = StringBuffer();
  for (final record in records ?? _ringBuffer) {
    buffer.write(
      '${record.time.toIso8601String()} '
      '[${record.level.name}] ${record.loggerName}: ${record.message}',
    );
    if (record.error != null) {
      buffer.write(' | error: ${record.error}');
    }
    if (record.stackTrace != null) {
      buffer.write('\n${record.stackTrace}');
    }
    buffer.writeln();
  }
  return buffer.toString();
}

/// Configures the hierarchical logger tree and starts the diagnostic buffer.
///
/// Call it once from `main()` before the first frame. In a release build only
/// warnings and errors are recorded; in debug builds everything is. The tests
/// that need log records call it explicitly with their own level.
void initAppLogging({Level? level}) {
  if (_initialized) return;
  _initialized = true;
  hierarchicalLoggingEnabled = true;
  Logger.root.level = level ?? (kReleaseMode ? Level.WARNING : Level.ALL);
  Logger.root.onRecord.listen(_record);
}

void _record(LogRecord record) {
  _ringBuffer.addLast(record);
  while (_ringBuffer.length > _ringBufferCapacity) {
    _ringBuffer.removeFirst();
  }
  if (kDebugMode) {
    debugPrint(
      '[${record.level.name}] ${record.loggerName}: ${record.message}'
      '${record.error == null ? '' : ' | ${record.error}'}',
    );
  }
}
