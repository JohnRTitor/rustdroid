import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_logger.dart';

final Logger _log = appLogger('core.secret_store');

/// A secret of the IDE.
///
/// Secrets never live in `settings.toml`, `shared_preferences` or the logs:
/// they are kept in the Android Keystore backed storage.
enum SecretKey {
  /// The GitHub personal access token.
  githubPat('rustdroid.github.pat'),

  /// The token of the GitHub OAuth device flow.
  githubOauthToken('rustdroid.github.oauth_token'),

  /// The password of an SSH session.
  sshPassword('rustdroid.ssh.password'),

  /// The passphrase of an SSH private key.
  sshPrivateKeyPassphrase('rustdroid.ssh.private_key_passphrase');

  const SecretKey(this.storageKey);

  /// The key the secret is stored under.
  final String storageKey;
}

/// The storage a secret is kept in.
///
/// It is an interface so the tests can use an in-memory implementation and
/// the app can use the Keystore backed one.
abstract interface class SecretStorage {
  /// Reads the secret stored under [key], `null` when there is none.
  Future<String?> read(String key);

  /// Stores [value] under [key].
  Future<void> write(String key, String value);

  /// Removes the secret stored under [key].
  Future<void> delete(String key);

  /// Removes every secret.
  Future<void> deleteAll();
}

/// The Android Keystore backed storage of the secrets.
///
/// On Android the values are encrypted with a key of the Android Keystore;
/// on the other platforms `flutter_secure_storage` uses the platform keychain.
class KeystoreSecretStorage implements SecretStorage {
  /// Creates the storage.
  KeystoreSecretStorage([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(storageNamespace: 'rustdroid'),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// An in-memory storage of the secrets.
///
/// It is used by the tests: it behaves like the Keystore backed storage but
/// forgets everything when the process ends.
class InMemorySecretStorage implements SecretStorage {
  /// Creates an empty storage, optionally with [initial] values.
  InMemorySecretStorage([
    Map<String, String> initial = const <String, String>{},
  ]) : _values = <String, String>{...initial};

  final Map<String, String> _values;

  /// The stored values, for the assertions of the tests.
  @visibleForTesting
  Map<String, String> get values => Map<String, String>.unmodifiable(_values);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<void> deleteAll() async => _values.clear();
}

/// The Keystore backed storage of the secrets of the IDE.
///
/// A failure is contained: a secret that cannot be read is reported as
/// absent and a secret that cannot be written is reported through
/// [lastError]. The value of a secret is never part of an error message and
/// never reaches the log.
class SecretStore {
  /// Creates a store on top of [storage].
  SecretStore({SecretStorage? storage})
    : _storage = storage ?? KeystoreSecretStorage();

  static SecretStore? _shared;

  /// The store of the app.
  static SecretStore get shared => _shared ??= SecretStore();

  /// Replaces the store of the app (test helper).
  @visibleForTesting
  static set shared(SecretStore? store) => _shared = store;

  final SecretStorage _storage;

  String? _lastError;

  /// The last error that occurred while reading or writing a secret.
  ///
  /// The message names the failure but never the secret.
  String? get lastError => _lastError;

  /// Reads a secret, `null` when it is not stored or cannot be read.
  Future<String?> read(SecretKey key) async {
    try {
      return await _storage.read(key.storageKey);
    } catch (error) {
      // The error of the platform may carry the stored value: only its type
      // is reported.
      _recordError(
        'Could not read the secret "${key.storageKey}" (${error.runtimeType}).',
      );
      return null;
    }
  }

  /// Stores a secret.
  ///
  /// An empty value removes the secret, so a cleared token never lingers in
  /// the storage.
  Future<void> write(SecretKey key, String value) async {
    try {
      final String trimmed = value.trim();
      if (trimmed.isEmpty) {
        await _storage.delete(key.storageKey);
      } else {
        await _storage.write(key.storageKey, trimmed);
      }
    } catch (error) {
      // The value is a credential: neither the value nor the platform error
      // may end up in the log.
      _recordError(
        'Could not persist the secret "${key.storageKey}" (${error.runtimeType}).',
      );
    }
  }

  /// Removes a secret.
  Future<void> delete(SecretKey key) async {
    try {
      await _storage.delete(key.storageKey);
    } catch (error) {
      _recordError(
        'Could not remove the secret "${key.storageKey}" (${error.runtimeType}).',
      );
    }
  }

  /// Removes every secret.
  Future<void> clear() async {
    try {
      await _storage.deleteAll();
    } catch (error) {
      _recordError('Could not remove the secrets (${error.runtimeType}).');
    }
  }

  /// Reads a secret, `null` when it is not stored.
  ///
  /// The failure of the storage is rethrown: a caller that must distinguish
  /// "no secret" from "could not read" (and must not overwrite a secret it
  /// could not read) uses this instead of [read].
  Future<String?> readStrict(SecretKey key) => _storage.read(key.storageKey);

  /// Removes every GitHub token, the personal access token and the OAuth
  /// token.
  Future<void> clearGithubToken() async {
    await delete(SecretKey.githubPat);
    await delete(SecretKey.githubOauthToken);
  }

  /// The GitHub token: the personal access token wins over the OAuth token.
  Future<String> githubToken() async {
    final String? pat = await read(SecretKey.githubPat);
    if (pat != null && pat.trim().isNotEmpty) return pat.trim();
    final String? oauth = await read(SecretKey.githubOauthToken);
    return oauth?.trim() ?? '';
  }

  /// Stores the GitHub personal access token.
  Future<void> setGithubPat(String token) => write(SecretKey.githubPat, token);

  /// Removes the GitHub personal access token.
  Future<void> clearGithubPat() => delete(SecretKey.githubPat);

  void _recordError(String message) {
    _lastError = message;
    // The message only names the key and the error type: a secret value or a
    // raw platform error never reaches the log.
    _log.warning(message);
  }
}
