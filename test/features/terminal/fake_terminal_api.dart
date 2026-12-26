import 'dart:async';

import 'package:rustdroid/src/rust/frb_generated.dart';
import 'package:rustdroid/src/rust/api/terminal.dart';

/// A fake native terminal API that records the PTY sessions of the app.
///
/// It lets the terminal tests observe the sessions a controller spawns and
/// stops without the Rust library.
class FakeTerminalApi implements RustLibApi {
  int _nextSessionId = 41;

  /// The arguments of every spawn call, in order.
  final List<Map<String, Object?>> spawnCalls = <Map<String, Object?>>[];

  /// The arguments of every SSH spawn call, in order.
  final List<Map<String, Object?>> sshSpawnCalls = <Map<String, Object?>>[];

  /// The ids of the sessions that were spawned, in order.
  final List<int> spawned = <int>[];

  /// The ids of the sessions that were killed, in order.
  final List<int> killed = <int>[];

  /// The arguments of every resize call, in order.
  final List<Map<String, int>> resizeCalls = <Map<String, int>>[];

  /// The payload of every write call, in order.
  final List<Map<String, Object?>> writes = <Map<String, Object?>>[];

  /// Error thrown by write/resize calls when set (simulates an ended session).
  Object? ioError;

  /// The event streams of the sessions, by session id.
  final Map<int, StreamController<TerminalEvent>> eventStreams =
      <int, StreamController<TerminalEvent>>{};

  /// The event stream of [sessionId], created on demand.
  StreamController<TerminalEvent> streamOf(int sessionId) =>
      eventStreams[sessionId] ??= StreamController<TerminalEvent>();

  /// Closes every open event stream (call from a tearDown).
  Future<void> closeStreams() async {
    for (final controller in eventStreams.values) {
      await controller.close();
    }
    eventStreams.clear();
  }

  @override
  Stream<TerminalEvent> crateApiTerminalStreamTerminalEvents({
    required int sessionId,
  }) => streamOf(sessionId).stream;

  @override
  Future<int> crateApiTerminalSpawnTerminal({
    required String cwd,
    String? command,
    required List<String> envKeys,
    required List<String> envValues,
    required int rows,
    required int cols,
  }) async {
    spawnCalls.add(<String, Object?>{
      'cwd': cwd,
      'command': command,
      'env': Map<String, String>.fromIterables(envKeys, envValues),
      'rows': rows,
      'cols': cols,
    });
    final sessionId = _nextSessionId++;
    spawned.add(sessionId);
    return sessionId;
  }

  @override
  Future<void> crateApiTerminalKillTerminal({required int sessionId}) async {
    killed.add(sessionId);
  }

  @override
  Future<int> crateApiTerminalSpawnSshTerminal({
    required String host,
    required int port,
    required String username,
    String? password,
    String? privateKeyPath,
    String? passphrase,
    required int rows,
    required int cols,
  }) async {
    sshSpawnCalls.add(<String, Object?>{
      'host': host,
      'port': port,
      'username': username,
      'password': password,
      'privateKeyPath': privateKeyPath,
      'passphrase': passphrase,
      'rows': rows,
      'cols': cols,
    });
    final sessionId = _nextSessionId++;
    spawned.add(sessionId);
    return sessionId;
  }

  @override
  bool crateApiTerminalIsTerminalAlive({
    required int sessionId,
  }) => true;

  @override
  Future<void> crateApiTerminalWriteTerminal({
    required int sessionId,
    required List<int> data,
  }) async {
    final error = ioError;
    if (error != null) throw error;
    writes.add(<String, Object?>{'sessionId': sessionId, 'data': data});
  }

  @override
  Future<void> crateApiTerminalResizeTerminal({
    required int sessionId,
    required int rows,
    required int cols,
  }) async {
    final error = ioError;
    if (error != null) throw error;
    resizeCalls.add(<String, int>{
      'sessionId': sessionId,
      'rows': rows,
      'cols': cols,
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      '${invocation.memberName} is not implemented by the fake terminal API',
    );
  }
}
