import 'package:flutter/foundation.dart';

/// How an SSH session authenticates.
enum SshAuthMethod {
  /// A password.
  password,

  /// A private key, optionally protected by a passphrase.
  privateKey,
}

/// The non-secret part of an SSH connection.
///
/// It is part of the [TerminalArgs] family key of a tab; the password and the
/// passphrase are handed to the controller right before the session starts
/// and are never kept in the key.
@immutable
class SshTarget {
  /// Creates an SSH target.
  const SshTarget({
    required this.host,
    this.port = 22,
    required this.username,
    this.authMethod = SshAuthMethod.password,
    this.privateKeyPath,
  });

  /// The host name or address.
  final String host;

  /// The SSH port.
  final int port;

  /// The user name.
  final String username;

  /// The authentication method.
  final SshAuthMethod authMethod;

  /// The private key file, for [SshAuthMethod.privateKey].
  final String? privateKeyPath;

  /// `user@host`, as it is shown in the tab.
  String get label => '$username@$host';

  @override
  bool operator ==(Object other) {
    return other is SshTarget &&
        other.host == host &&
        other.port == port &&
        other.username == username &&
        other.authMethod == authMethod &&
        other.privateKeyPath == privateKeyPath;
  }

  @override
  int get hashCode =>
      Object.hash(host, port, username, authMethod, privateKeyPath);

  @override
  String toString() => 'SshTarget($label:$port)';
}

/// An SSH connection the user asked for, including its secrets.
///
/// The secrets live only as long as the connect dialog and the session start:
/// they are not part of the tab key.
class SshConnection {
  /// Creates the connection.
  const SshConnection({required this.target, this.password, this.passphrase});

  /// The non-secret part of the connection.
  final SshTarget target;

  /// The password, for [SshAuthMethod.password].
  final String? password;

  /// The passphrase of the private key, for [SshAuthMethod.privateKey].
  final String? passphrase;
}
