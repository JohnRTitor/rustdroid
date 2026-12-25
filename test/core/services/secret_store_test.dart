import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/secret_store.dart';

/// A storage whose Keystore is not available.
///
/// The error deliberately contains the value it failed to write: a real
/// platform error can carry it too, and the store must never let it reach the
/// log.
class _FailingStorage implements SecretStorage {
  @override
  Future<String?> read(String key) async =>
      throw StateError('the Keystore is not available');

  @override
  Future<void> write(String key, String value) async =>
      throw StateError('could not write $value');

  @override
  Future<void> delete(String key) async =>
      throw StateError('the Keystore is not available');

  @override
  Future<void> deleteAll() async =>
      throw StateError('the Keystore is not available');
}

void main() {
  late InMemorySecretStorage storage;
  late SecretStore store;

  setUp(() {
    storage = InMemorySecretStorage();
    store = SecretStore(storage: storage);
  });

  test('a secret that was never stored is null', () async {
    expect(await store.read(SecretKey.githubPat), isNull);
    expect(store.lastError, isNull);
  });

  test('round trips a secret', () async {
    await store.write(SecretKey.githubPat, 'ghp_secret');

    expect(await store.read(SecretKey.githubPat), 'ghp_secret');
    expect(store.lastError, isNull);
  });

  test('trims the stored token', () async {
    await store.setGithubPat('  ghp_secret\n');

    expect(await store.read(SecretKey.githubPat), 'ghp_secret');
  });

  test('an empty value removes the secret', () async {
    await store.setGithubPat('ghp_secret');

    await store.setGithubPat('   ');

    expect(await store.read(SecretKey.githubPat), isNull);
    expect(storage.values, isEmpty);
  });

  test('deleting one secret keeps the others', () async {
    await store.setGithubPat('ghp_secret');
    await store.write(SecretKey.sshPassword, 'hunter2');

    await store.clearGithubPat();

    expect(await store.read(SecretKey.githubPat), isNull);
    expect(await store.read(SecretKey.sshPassword), 'hunter2');
  });

  test('clear removes every secret', () async {
    await store.setGithubPat('ghp_secret');
    await store.write(SecretKey.githubOauthToken, 'oauth_token');

    await store.clear();

    expect(storage.values, isEmpty);
  });

  test('githubToken prefers the personal access token', () async {
    await store.write(SecretKey.githubOauthToken, 'oauth_token');
    expect(await store.githubToken(), 'oauth_token');

    await store.setGithubPat('ghp_secret');
    expect(await store.githubToken(), 'ghp_secret');
  });

  test('a read failure is contained', () async {
    final SecretStore failing = SecretStore(storage: _FailingStorage());

    expect(await failing.read(SecretKey.githubPat), isNull);
    expect(failing.lastError, isNotNull);
  });

  test('a write failure is contained and never leaks the secret', () async {
    final List<String> logs = <String>[];
    final DebugPrintCallback original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
    addTearDown(() => debugPrint = original);

    final SecretStore failing = SecretStore(storage: _FailingStorage());
    await failing.setGithubPat('ghp_supersecret');

    expect(failing.lastError, isNotNull);
    expect(failing.lastError, isNot(contains('ghp_supersecret')));
    expect(failing.lastError, contains('StateError'));
    expect(logs.join('\n'), isNot(contains('ghp_supersecret')));
  });
}
