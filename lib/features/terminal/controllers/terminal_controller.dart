import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:terminal_view/terminal_view.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/services/foreground_service_bridge.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../src/rust/api/terminal.dart' as terminal_api;
import '../../../src/rust/api/terminal.dart';
import '../models/ssh_target.dart';
import '../models/terminal_themes.dart';

part 'terminal_controller.freezed.dart';
part 'terminal_controller.g.dart';

final Logger _log = appLogger('terminal.controller');

/// Where a terminal tab runs and what it starts.
sealed class TerminalTarget {
  const TerminalTarget();

  /// The text shown for the tab and in notifications.
  String get label;
}

/// A shell or command on the device.
final class LocalTerminalTarget extends TerminalTarget {
  /// Creates a local target.
  LocalTerminalTarget({
    required this.cwd,
    this.command,
    Map<String, String> env = const <String, String>{},
  }) : env = Map<String, String>.unmodifiable(env);

  /// The working directory of the session.
  final String cwd;

  /// The command that replaces the default shell, if any.
  final String? command;

  /// The extra environment of the session.
  final Map<String, String> env;

  @override
  String get label => cwd;

  @override
  bool operator ==(Object other) {
    return other is LocalTerminalTarget &&
        other.cwd == cwd &&
        other.command == command &&
        mapEquals(other.env, env);
  }

  @override
  int get hashCode => Object.hash(
    cwd,
    command,
    Object.hashAllUnordered(
      env.entries.map(
        (MapEntry<String, String> entry) => Object.hash(entry.key, entry.value),
      ),
    ),
  );
}

/// A shell on a remote host.
final class SshTerminalTarget extends TerminalTarget {
  /// Creates an SSH target from the non-secret part of a connection.
  const SshTerminalTarget(this.target);

  /// The connection target.
  final SshTarget target;

  @override
  String get label => target.label;

  @override
  bool operator ==(Object other) =>
      other is SshTerminalTarget && other.target == target;

  @override
  int get hashCode => target.hashCode;
}

/// The configuration of one terminal tab.
///
/// It is the key of the [TerminalController] family: every tab passes its own
/// [tabId], so two tabs with the same working directory, command and
/// environment still get independent controllers (and independent PTYs).
@freezed
abstract class TerminalArgs with _$TerminalArgs {
  // Empty constructor so the generated class inherits [toString].
  const TerminalArgs._();

  /// Creates the configuration of a terminal tab.
  const factory TerminalArgs({
    /// The id of the tab, unique for the whole app run.
    ///
    /// Two tabs never share it, not even when they are opened from different
    /// terminal pages with an otherwise equal configuration.
    required int tabId,

    /// Where the session runs and what it starts.
    required TerminalTarget target,

    /// The initial font size of the terminal view.
    @Default(13.0) double initialFontSize,

    /// The Flutter font family of the terminal text.
    @Default(kAppMonoFontFamily) String initialFontFamily,

    /// Whether the virtual extra keys bar is shown initially.
    @Default(true) bool initialShowExtraKeys,

    /// Whether the cursor blinks initially.
    @Default(true) bool initialCursorBlink,

    /// The id of the initial terminal color scheme.
    @Default('rustdroid_dark') String initialThemeId,
  }) = _TerminalArgs;

  @override
  String toString() => 'TerminalArgs(tabId: $tabId, target: $target)';
}

/// The observable state of one terminal tab.
///
/// The `terminal_view` [Terminal] buffer is deliberately not part of it: the terminal
/// view listens to the buffer directly, the state only holds the values the
/// widgets rebuild on.
@freezed
abstract class TerminalState with _$TerminalState {
  const TerminalState._();

  /// Creates the state of a fresh terminal tab.
  ///
  /// The nullable fields are replaced by [copyWith] when they are passed:
  /// passing `null` for [sessionId] clears it.
  const factory TerminalState({
    /// The native PTY session, `null` while no session is running.
    int? sessionId,

    /// Whether the PTY session is running.
    @Default(false) bool isRunning,

    /// The font size of the terminal view.
    @Default(13.0) double fontSize,

    /// The Flutter font family of the terminal text.
    @Default(kAppMonoFontFamily) String fontFamily,

    /// Whether the virtual extra keys bar is shown.
    @Default(true) bool showExtraKeys,

    /// Whether the terminal cursor blinks.
    @Default(true) bool cursorBlink,

    /// The id of the active terminal color scheme.
    @Default('rustdroid_dark') String themeId,

    /// Whether the virtual CTRL modifier is armed.
    @Default(false) bool isCtrlActive,

    /// Whether the virtual ALT modifier is armed.
    @Default(false) bool isAltActive,

    /// Whether the virtual SHIFT modifier is armed.
    @Default(false) bool isShiftActive,

    /// Timestamp when the active session started, if known.
    DateTime? startedAt,

    /// Exit code of the most recently finished session, if any.
    int? lastExitCode,

    /// Error message from the most recently failed session, if any.
    String? lastError,

    /// Last reported PTY column count.
    @Default(80) int cols,

    /// Last reported PTY row count.
    @Default(24) int rows,

    /// Resolved shell binary or command reported by the native session manager.
    String? resolvedCommand,

    /// Last known working directory requested for this tab.
    String? currentCwd,

    /// History of commands sent via the Termux-style command input bar.
    @Default(<String>[]) List<String> commandHistory,
  }) = _TerminalState;

  /// The xterm color scheme of the active terminal theme.
  TerminalTheme get theme => terminalThemePresetById(themeId).theme;
}

/// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
/// the I/O streaming and the virtual extra keys.
///
/// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
/// page watches its own instance, so the tabs have independent sessions and an
/// inactive tab keeps its session running while another tab is shown. The
/// provider is kept alive for the same reason; the page disposes the instance
/// of a tab explicitly when the tab is closed.
///
/// The home directory, the Git identity and the SSH secrets are not part of
/// the family key: they are not observable, they are only read when a session
/// is spawned and they are loaded asynchronously after the tab was created.
/// [configure] stores them right before [startSession] runs. The environment
/// of the run configuration, in contrast, is fixed for the lifetime of a tab
/// and is part of [TerminalArgs].
@Riverpod(keepAlive: true)
class TerminalController extends _$TerminalController {
  /// The `terminal_view` buffer of the tab.
  ///
  /// It is recreated by every build, the terminal view listens to it directly.
  late Terminal _terminal;

  /// The subscription to the output stream of the session.
  StreamSubscription<TerminalEvent>? _eventSubscription;

  /// The subscription to global notification Stop actions.
  StreamSubscription<void>? _stoppedSubscription;

  /// Streaming UTF-8 decoder so multi-byte characters split across PTY chunks
  /// are reassembled instead of replaced with U+FFFD.
  ByteConversionSink? _utf8Sink;

  /// The size the PTY is spawned with.
  int _cols = 80;
  int _rows = 24;

  /// The token of the foreground session of this tab, if it registered one.
  int? _foregroundToken;

  /// The native session id, mirrored for the cleanup that runs after the
  /// state is no longer readable.
  int? _sessionId;

  /// Whether the provider was disposed; async work must not touch it
  /// afterwards.
  bool _isDisposed = false;

  /// The shell home directory (app storage).
  ///
  /// When set, the native layer bootstraps `$HOME/.gitconfig` and `$HOME/tmp`
  /// for the session.
  String? _homeDir;

  /// The Git author name written into the bootstrapped `.gitconfig`.
  String? _gitUserName;

  /// The Git author e-mail written into the bootstrapped `.gitconfig`.
  String? _gitUserEmail;

  /// The password of an SSH tab, kept only until the session starts.
  String? _sshPassword;

  /// The passphrase of the private key of an SSH tab.
  String? _sshPassphrase;

  @override
  TerminalState build(TerminalArgs args) {
    // A kept alive provider can build again after it was invalidated, the
    // resources of the previous build are gone at that point.
    _isDisposed = false;
    _sessionId = null;
    _foregroundToken = null;
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;

    final terminal = Terminal(maxLines: 10000);
    terminal.onOutput = _handleTerminalOutput;
    terminal.onResize = (width, height, pixelWidth, pixelHeight) {
      resize(width, height);
    };
    _terminal = terminal;
    _resetUtf8Decoder();

    unawaited(_stoppedSubscription?.cancel());
    _stoppedSubscription = ForegroundServiceBridge.onSessionsStopped.listen((
      _,
    ) {
      if (_isDisposed) return;
      _foregroundToken = null;
      if (_sessionId != null || state.isRunning) {
        unawaited(_eventSubscription?.cancel());
        _eventSubscription = null;
        _sessionId = null;
        try {
          _utf8Sink?.close();
        } catch (_) {}
        _utf8Sink = null;
        if (state.isRunning) {
          state = state.copyWith(sessionId: null, isRunning: false);
          _terminal.write(
            '\r\n\x1b[33m[Session stopped from notification]\x1b[0m\r\n',
          );
        }
      }
    });

    ref.onDispose(_handleDispose);

    return TerminalState(
      fontSize: args.initialFontSize,
      fontFamily: args.initialFontFamily,
      showExtraKeys: args.initialShowExtraKeys,
      cursorBlink: args.initialCursorBlink,
      themeId: args.initialThemeId,
    );
  }

  /// The `terminal_view` buffer of the tab.
  ///
  /// The terminal view listens to it directly; it is not copied into
  /// [TerminalState] on purpose.
  Terminal get terminal => _terminal;

  /// Sets the session configuration that is only read when a session spawns.
  ///
  /// The home directory, the Git identity and the SSH secrets are loaded
  /// after the tab was created, so they cannot be part of the family key.
  /// They are not observable either: the widgets never rebuild on them, they
  /// are only passed to the native layer by [startSession].
  void configure({
    String? homeDir,
    String? gitUserName,
    String? gitUserEmail,
    String? sshPassword,
    String? sshPassphrase,
  }) {
    _homeDir = homeDir;
    _gitUserName = gitUserName;
    _gitUserEmail = gitUserEmail;
    _sshPassword = sshPassword;
    _sshPassphrase = sshPassphrase;
  }

  /// Spawns a local PTY with the configured environment.
  Future<int> _spawnLocal({
    required String cwd,
    required String? command,
    required Map<String, String> extraEnv,
  }) {
    final env = <String, String>{};
    if (_homeDir != null) env['HOME'] = _homeDir!;
    if (_gitUserName != null) env['GIT_AUTHOR_NAME'] = _gitUserName!;
    if (_gitUserEmail != null) env['GIT_AUTHOR_EMAIL'] = _gitUserEmail!;
    // The environment of the run configuration wins over the defaults -
    // except the reserved variables of the exec interposer, which a project
    // must never be able to redirect.
    for (final MapEntry<String, String> entry in extraEnv.entries) {
      if (entry.key.startsWith('RUSTDROID_')) continue;
      env[entry.key] = entry.value;
    }
    return terminal_api.spawnTerminal(
      cwd: cwd,
      command: command,
      envKeys: env.keys.toList(),
      envValues: env.values.toList(),
      rows: _rows,
      cols: _cols,
    );
  }

  /// Start or restart the PTY terminal process.
  Future<void> startSession() async {
    if (_isDisposed) return;
    await stopSession();
    if (_isDisposed) return;

    final TerminalTarget target = args.target;
    try {
      final int sessionId = switch (target) {
        SshTerminalTarget(:final SshTarget target) =>
          await terminal_api.spawnSshTerminal(
            host: target.host,
            port: target.port,
            username: target.username,
            password: target.authMethod == SshAuthMethod.password
                ? _sshPassword
                : null,
            privateKeyPath: target.authMethod == SshAuthMethod.privateKey
                ? target.privateKeyPath
                : null,
            passphrase: target.authMethod == SshAuthMethod.privateKey
                ? _sshPassphrase
                : null,
            rows: _rows,
            cols: _cols,
          ),
        LocalTerminalTarget(
          :final String cwd,
          :final String? command,
          :final Map<String, String> env,
        ) =>
          await _spawnLocal(cwd: cwd, command: command, extraEnv: env),
      };
      if (_isDisposed) {
        // The tab was closed while the session spawned: stop the orphan session.
        unawaited(_kill(sessionId));
        return;
      }
      _sessionId = sessionId;
      _resetUtf8Decoder();
      String? resolvedCommand;
      String? initialCwd = switch (target) {
        LocalTerminalTarget(:final String cwd) => cwd,
        SshTerminalTarget() => null,
      };
      try {
        for (final info in terminal_api.listTerminalSessions()) {
          if (info.id == sessionId) {
            resolvedCommand = info.command;
            if (info.cwd.isNotEmpty) initialCwd = info.cwd;
            break;
          }
        }
      } catch (_) {
        // Session listing is best-effort for diagnostics metadata.
      }
      state = state.copyWith(
        sessionId: sessionId,
        isRunning: true,
        startedAt: DateTime.now(),
        lastExitCode: null,
        lastError: null,
        cols: _cols,
        rows: _rows,
        resolvedCommand: resolvedCommand,
        currentCwd: initialCwd,
      );
      _startEventStream(sessionId);

      // The token is registered inside the call: a disposal or early exit
      // during the service start still releases it below.
      final int token = await ForegroundServiceBridge.begin(
        label: 'Terminal session running',
      );
      if (_isDisposed || _sessionId != sessionId) {
        await ForegroundServiceBridge.end(token);
        return;
      }
      _foregroundToken = token;
    } catch (e) {
      final errorText = '$e';
      _terminal.write(
        '\x1b[31m[RustDroid] Failed to start the session: $errorText\x1b[0m\r\n',
      );
      if (!_isDisposed) {
        state = state.copyWith(isRunning: false, lastError: errorText);
      }
    }
  }

  /// Follows the output stream of the session.
  ///
  /// The Rust core pushes the output and the final exit code through one
  /// stream: no polling timer is needed.
  void _startEventStream(int sessionId) {
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = terminal_api
        .streamTerminalEvents(sessionId: sessionId)
        .listen(
          _onTerminalEvent,
          onError: (Object error) {
            _log.warning('Terminal stream error: $error');
            _finishSession();
          },
          onDone: _finishSession,
        );
  }

  void _resetUtf8Decoder() {
    try {
      _utf8Sink?.close();
    } catch (_) {}
    _utf8Sink = const Utf8Decoder(allowMalformed: true).startChunkedConversion(
      _ImmediateStringSink((chunk) {
        if (!_isDisposed) _terminal.write(chunk);
      }),
    );
  }

  /// Applies one event of the session stream.
  void _onTerminalEvent(TerminalEvent event) {
    if (_isDisposed) return;
    switch (event) {
      case TerminalEvent_Output(:final field0):
        if (_utf8Sink == null) {
          _resetUtf8Decoder();
        }
        _utf8Sink!.add(field0);
      case TerminalEvent_Exited(:final field0):
        _finishSession(exitCode: field0);
      case TerminalEvent_Error(:final field0):
        _log.warning('Terminal session failed: $field0');
        _terminal.write('\r\n\x1b[31m[RustDroid] $field0\x1b[0m\r\n');
        _finishSession(suppressBanner: true, errorMessage: field0);
    }
  }

  /// Marks the session as finished and reports the exit code once.
  void _finishSession({
    int? exitCode,
    bool suppressBanner = false,
    String? errorMessage,
  }) {
    if (_isDisposed) return;
    _eventSubscription = null;
    _sessionId = null;
    try {
      _utf8Sink?.close();
    } catch (_) {}
    _utf8Sink = null;
    // The session no longer needs the foreground service, also when it
    // ended on its own (a shell that exits without a stop).
    final int? token = _foregroundToken;
    _foregroundToken = null;
    if (token != null) unawaited(ForegroundServiceBridge.end(token));
    if (!state.isRunning) {
      if (errorMessage != null) {
        state = state.copyWith(lastError: errorMessage);
      }
      return;
    }
    state = state.copyWith(
      sessionId: null,
      isRunning: false,
      lastExitCode: exitCode,
      lastError: errorMessage ?? state.lastError,
    );
    if (suppressBanner) return;
    _terminal.write(
      exitCode == null
          ? '\r\n\x1b[33m[Process completed]\x1b[0m\r\n'
          : '\r\n\x1b[33m[Process exited with code $exitCode]\x1b[0m\r\n',
    );
  }

  /// Stop the active terminal session.
  Future<void> stopSession() async {
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;

    final sessionId = _sessionId;
    if (sessionId != null) {
      _sessionId = null;
      await _kill(sessionId);
    }

    if (!_isDisposed) {
      state = state.copyWith(sessionId: null, isRunning: false);
    }

    final int? token = _foregroundToken;
    _foregroundToken = null;
    if (token != null) {
      await ForegroundServiceBridge.end(token);
    }
  }

  /// Terminate or kill the running terminal session.
  Future<void> killSession() => stopSession();

  /// Restart the terminal session.
  Future<void> restartSession() async {
    _terminal.write('\r\n\x1b[34m[Restarting session...]\x1b[0m\r\n');
    await startSession();
  }

  /// Re-runs the last command launched for this tab.
  ///
  /// "Last command" is the command configured on the tab's
  /// [LocalTerminalTarget]. This is only meaningful for local command tabs
  /// (build/run task tabs); plain shell and SSH tabs do not have a rerunnable
  /// command.
  Future<void> rerunLastCommand() async {
    final target = args.target;
    if (target is! LocalTerminalTarget || target.command == null) {
      _terminal.write(
        '\r\n\x1b[33m[No command to rerun for this tab.]\x1b[0m\r\n',
      );
      return;
    }
    _terminal.write('\r\n\x1b[34m[Re-running last command...]\x1b[0m\r\n');
    await startSession();
  }

  /// Kills a native PTY session, ignoring a session that is already gone.
  Future<void> _kill(int sessionId) async {
    try {
      await terminal_api.killTerminal(sessionId: sessionId);
    } catch (error) {
      _log.warning('Failed to stop the terminal session: $error');
    }
  }

  /// Releases the resources of the tab when the provider is disposed.
  ///
  /// This runs inside `ref.onDispose`, where `ref` and `state` must not be
  /// used anymore, so it only touches the mirrored private fields. It keeps
  /// the cleanup semantics of the previous implementation: the read loop is
  /// cancelled and the PTY session is stopped.
  void _handleDispose() {
    _isDisposed = true;
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;
    unawaited(_stoppedSubscription?.cancel());
    _stoppedSubscription = null;
    try {
      _utf8Sink?.close();
    } catch (_) {}
    _utf8Sink = null;

    final sessionId = _sessionId;
    _sessionId = null;
    if (sessionId != null) unawaited(_kill(sessionId));

    final int? token = _foregroundToken;
    _foregroundToken = null;
    if (token != null) unawaited(ForegroundServiceBridge.end(token));
  }

  void _handleTerminalOutput(String output) {
    if (_isDisposed) return;
    final sessionId = _sessionId;
    if (sessionId == null || !state.isRunning) return;

    List<int> bytes;
    if (state.isCtrlActive && output.isNotEmpty) {
      // Map first char with Ctrl modifier
      final charCode = output.codeUnitAt(0);
      final ctrlCode = _toCtrlCode(charCode);
      bytes = [ctrlCode, ...utf8.encode(output.substring(1))];
      state = state.copyWith(isCtrlActive: false, isShiftActive: false);
    } else if (state.isAltActive && output.isNotEmpty) {
      // Prepend ESC (0x1B) for Alt modifier
      bytes = [0x1B, ...utf8.encode(output)];
      state = state.copyWith(isAltActive: false, isShiftActive: false);
    } else if (state.isShiftActive && output.isNotEmpty) {
      final shifted = _applyShift(output);
      bytes = utf8.encode(shifted);
      state = state.copyWith(isShiftActive: false);
    } else {
      bytes = utf8.encode(output);
    }

    _write(sessionId, bytes);
  }

  String _applyShift(String input) {
    if (input.isEmpty) return input;
    final first = input.substring(0, 1);
    final rest = input.substring(1);
    const shiftMap = <String, String>{
      '1': '!',
      '2': '@',
      '3': '#',
      '4': r'$',
      '5': '%',
      '6': '^',
      '7': '&',
      '8': '*',
      '9': '(',
      '0': ')',
      '-': '_',
      '=': '+',
      '[': '{',
      ']': '}',
      '\\': '|',
      ';': ':',
      "'": '"',
      ',': '<',
      '.': '>',
      '/': '?',
      '`': '~',
    };
    final mapped = shiftMap[first] ?? first.toUpperCase();
    return '$mapped$rest';
  }

  /// Sends [data] to [sessionId], absorbing races with a session that just
  /// ended so fire-and-forget writes never become unhandled exceptions.
  void _write(int sessionId, List<int> data) {
    unawaited(
      terminal_api.writeTerminal(sessionId: sessionId, data: data).catchError((
        Object error,
      ) {
        _log.warning('Failed to write to terminal session #$sessionId: $error');
      }),
    );
  }

  int _toCtrlCode(int code) {
    if (code >= 97 && code <= 122) {
      // a-z -> 1-26
      return code - 96;
    } else if (code >= 65 && code <= 90) {
      // A-Z -> 1-26
      return code - 64;
    }
    return code;
  }

  /// Send a specific virtual extra key code.
  void sendExtraKey(String key) {
    if (_isDisposed) return;
    if (key == 'CTRL') {
      state = state.copyWith(isCtrlActive: !state.isCtrlActive);
      return;
    }
    if (key == 'ALT') {
      state = state.copyWith(isAltActive: !state.isAltActive);
      return;
    }
    if (key == 'SHIFT') {
      state = state.copyWith(isShiftActive: !state.isShiftActive);
      return;
    }

    final sessionId = _sessionId;
    if (sessionId == null || !state.isRunning) return;

    // Apply sticky SHIFT to printable extra keys, then clear it.
    final bool shiftActive = state.isShiftActive;
    if (shiftActive) {
      state = state.copyWith(isShiftActive: false);
    }

    List<int> bytes = [];
    switch (key) {
      case 'ESC':
        bytes = [0x1B];
        break;
      case 'TAB':
        bytes = [0x09];
        break;
      case 'UP':
        bytes = [0x1B, 0x5B, 0x41]; // \x1b[A
        break;
      case 'DOWN':
        bytes = [0x1B, 0x5B, 0x42]; // \x1b[B
        break;
      case 'RIGHT':
        bytes = [0x1B, 0x5B, 0x43]; // \x1b[C
        break;
      case 'LEFT':
        bytes = [0x1B, 0x5B, 0x44]; // \x1b[D
        break;
      case 'HOME':
        bytes = [0x1B, 0x5B, 0x48]; // \x1b[H
        break;
      case 'END':
        bytes = [0x1B, 0x5B, 0x46]; // \x1b[F
        break;
      case 'PGUP':
        bytes = [0x1B, 0x5B, 0x35, 0x7E]; // \x1b[5~
        break;
      case 'PGDN':
        bytes = [0x1B, 0x5B, 0x36, 0x7E]; // \x1b[6~
        break;
      case 'DEL':
        bytes = [0x1B, 0x5B, 0x33, 0x7E]; // \x1b[3~
        break;
      case '-':
      case '/':
        final char = shiftActive ? _applyShift(key) : key;
        bytes = utf8.encode(char);
        break;
    }

    if (bytes.isNotEmpty) {
      _write(sessionId, bytes);
    }
  }

  /// Sends a full command line from the Termux-style input bar followed by CR.
  void sendCommandLine(String command) {
    if (_isDisposed) return;
    final sessionId = _sessionId;
    if (sessionId == null || !state.isRunning) return;

    _write(sessionId, utf8.encode('$command\r'));
    final trimmed = command.trim();
    if (trimmed.isEmpty) return;

    final nextHistory = List<String>.of(state.commandHistory);
    if (nextHistory.isEmpty || nextHistory.last != trimmed) {
      nextHistory.add(trimmed);
      if (nextHistory.length > 50) {
        nextHistory.removeAt(0);
      }
      state = state.copyWith(
        commandHistory: List<String>.unmodifiable(nextHistory),
      );
    }
  }

  /// Jumps the running shell to [path] via a safely quoted `cd` command.
  void jumpToDirectory(String path) {
    if (_isDisposed) return;
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;
    final sessionId = _sessionId;
    if (sessionId == null || !state.isRunning) return;

    final quoted = "'${trimmed.replaceAll("'", "'\\''")}'";
    _write(sessionId, utf8.encode('cd $quoted\r'));
    state = state.copyWith(currentCwd: trimmed);
  }

  /// Current PTY column count (updated synchronously during layout without
  /// triggering provider rebuilds).
  int get cols => _cols;

  /// Current PTY row count (updated synchronously during layout without
  /// triggering provider rebuilds).
  int get rows => _rows;

  /// Resize PTY terminal dimensions.
  void resize(int cols, int rows) {
    _cols = cols;
    _rows = rows;
    final sessionId = _sessionId;
    if (sessionId == null || !state.isRunning) return;
    unawaited(
      terminal_api
          .resizeTerminal(sessionId: sessionId, rows: rows, cols: cols)
          .catchError((Object error) {
            _log.warning(
              'Failed to resize terminal session #$sessionId: $error',
            );
          }),
    );
  }

  /// Selects the font size of the terminal view.
  void setFontSize(double size) {
    if (_isDisposed) return;
    state = state.copyWith(fontSize: size);
  }

  /// Select the terminal color scheme.
  void setThemeId(String id) {
    if (_isDisposed) return;
    state = state.copyWith(themeId: id);
  }

  /// Shows or hides the virtual extra keys bar.
  void toggleShowExtraKeys() {
    if (_isDisposed) return;
    state = state.copyWith(showExtraKeys: !state.showExtraKeys);
  }

  /// Enables or disables the blinking cursor.
  void setCursorBlink(bool value) {
    if (_isDisposed) return;
    state = state.copyWith(cursorBlink: value);
  }
}

/// A [StringConversionSink] that forwards every decoded chunk immediately
/// instead of buffering until [close] (unlike
/// [StringConversionSink.withCallback]).
class _ImmediateStringSink extends StringConversionSinkBase {
  _ImmediateStringSink(this._onChunk);

  final void Function(String chunk) _onChunk;

  @override
  void addSlice(String str, int start, int end, bool isLast) {
    if (start < end) {
      _onChunk(
        start == 0 && end == str.length ? str : str.substring(start, end),
      );
    }
  }

  @override
  void close() {}
}
