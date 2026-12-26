import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/services/secret_store.dart';
import '../../../core/services/settings_store.dart';
import '../../../src/rust/api/settings.dart' as model;
import '../models/ssh_target.dart';

/// Collects the connection of an SSH terminal tab.
///
/// The dialog only returns the connection: the tab is created and started by
/// the terminal page, which keeps the secrets out of the tab key. Saved
/// profiles (host, user, authentication) are persisted in `settings.toml`, the
/// password and the key passphrase in the Keystore backed [SecretStore].
class SshConnectDialog extends StatefulWidget {
  /// Creates the dialog.
  const SshConnectDialog({super.key, this.store});

  /// The settings the profiles are read from and written to.
  final SettingsStore? store;

  /// Shows the dialog, `null` when the user cancelled it.
  static Future<SshConnection?> show(
    BuildContext context, {
    SettingsStore? store,
  }) {
    return showDialog<SshConnection>(
      context: context,
      builder: (ctx) => SshConnectDialog(store: store),
    );
  }

  @override
  State<SshConnectDialog> createState() => _SshConnectDialogState();
}

class _SshConnectDialogState extends State<SshConnectDialog> {
  final TextEditingController _host = TextEditingController();
  final TextEditingController _port = TextEditingController(text: '22');
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _keyPath = TextEditingController();
  final TextEditingController _passphrase = TextEditingController();

  SshAuthMethod _auth = SshAuthMethod.password;
  String? _error;
  String? _selectedProfileId;
  bool _saveProfile = true;
  List<model.SshProfile> _profiles = const <model.SshProfile>[];

  @override
  void initState() {
    super.initState();
    _profiles = widget.store?.sshProfiles ?? const <model.SshProfile>[];
    unawaited(_loadSecrets());
  }

  /// Fills the secret fields with the stored ones (they are shared by the
  /// profiles, the dialog never shows a stored value in the profile itself).
  Future<void> _loadSecrets() async {
    final SecretStore secrets = SecretStore.shared;
    final String? password = await secrets.read(SecretKey.sshPassword);
    final String? passphrase = await secrets.read(
      SecretKey.sshPrivateKeyPassphrase,
    );
    if (!mounted) return;
    if (_password.text.isEmpty && password != null) _password.text = password;
    if (_passphrase.text.isEmpty && passphrase != null) {
      _passphrase.text = passphrase;
    }
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    _keyPath.dispose();
    _passphrase.dispose();
    super.dispose();
  }

  /// Applies a saved profile to the fields.
  void _selectProfile(String? id) {
    setState(() {
      _selectedProfileId = id;
      if (id == null) return;
      final model.SshProfile profile = _profiles.firstWhere(
        (profile) => profile.id == id,
      );
      _host.text = profile.host;
      _port.text = profile.port.toString();
      _username.text = profile.username;
      _auth = profile.authMethod == 'private_key'
          ? SshAuthMethod.privateKey
          : SshAuthMethod.password;
      _keyPath.text = profile.privateKeyPath;
    });
  }

  /// The saved profile with [id], `null` when it does not exist any more.
  model.SshProfile? _profileById(String? id) {
    for (final model.SshProfile profile in _profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  /// Persists the non-secret part of the connection and the secrets.
  Future<void> _save(
    SshTarget target,
    String? password,
    String? passphrase,
  ) async {
    final SettingsStore? store = widget.store;
    if (_saveProfile && store != null) {
      final model.SshProfile? existing = _profileById(_selectedProfileId);
      final model.SshProfile profile = model.SshProfile(
        id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        label: target.label,
        host: target.host,
        port: target.port,
        username: target.username,
        authMethod: target.authMethod == SshAuthMethod.privateKey
            ? 'private_key'
            : 'password',
        privateKeyPath: target.privateKeyPath ?? '',
      );
      // One profile per host, user and method: connecting again updates it
      // instead of adding a duplicate.
      final List<model.SshProfile> updated = <model.SshProfile>[
        for (final model.SshProfile other in _profiles)
          if (other.id != profile.id &&
              !(other.host == profile.host &&
                  other.username == profile.username &&
                  other.authMethod == profile.authMethod))
            other,
        profile,
      ];
      await store.setSshProfiles(updated);
    }

    final SecretStore secrets = SecretStore.shared;
    if (password != null) await secrets.write(SecretKey.sshPassword, password);
    if (passphrase != null) {
      await secrets.write(SecretKey.sshPrivateKeyPassphrase, passphrase);
    }
  }

  /// Validates the fields and returns the connection through the navigator.
  void _connect() {
    final String host = _host.text.trim();
    final String username = _username.text.trim();
    final int? port = int.tryParse(_port.text.trim());
    final String keyPath = _keyPath.text.trim();

    final String? error = switch (true) {
      _ when host.isEmpty => 'Enter the host of the server.',
      _ when username.isEmpty => 'Enter the user name.',
      _ when port == null || port <= 0 || port > 65535 =>
        'Enter a valid port (1-65535).',
      _ when _auth == SshAuthMethod.password && _password.text.isEmpty =>
        'Enter the password (or switch to a private key).',
      _ when _auth == SshAuthMethod.privateKey && keyPath.isEmpty =>
        'Enter the path of the private key.',
      _ => null,
    };
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    final SshTarget target = SshTarget(
      host: host,
      port: port!,
      username: username,
      authMethod: _auth,
      privateKeyPath: _auth == SshAuthMethod.privateKey ? keyPath : null,
    );
    final String? password = _auth == SshAuthMethod.password
        ? _password.text
        : null;
    final String? passphrase = _auth == SshAuthMethod.privateKey
        ? (_passphrase.text.isEmpty ? null : _passphrase.text)
        : null;
    unawaited(_save(target, password, passphrase));
    Navigator.of(context).pop(
      SshConnection(target: target, password: password, passphrase: passphrase),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Row(
        children: <Widget>[
          Icon(Icons.dns_outlined),
          SizedBox(width: 10),
          Text('New SSH Terminal'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_profiles.isNotEmpty) ...<Widget>[
              DropdownButtonFormField<String?>(
                initialValue: _selectedProfileId,
                decoration: const InputDecoration(
                  labelText: 'Saved profile',
                  prefixIcon: Icon(Icons.bookmark_outline),
                ),
                items: <DropdownMenuItem<String?>>[
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('New connection'),
                  ),
                  for (final model.SshProfile profile in _profiles)
                    DropdownMenuItem<String?>(
                      value: profile.id,
                      child: Text(
                        profile.label.isEmpty
                            ? '${profile.username}@${profile.host}'
                            : profile.label,
                      ),
                    ),
                ],
                onChanged: _selectProfile,
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _host,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Host',
                hintText: 'example.com',
                prefixIcon: Icon(Icons.public),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                      labelText: 'User',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _port,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<SshAuthMethod>(
              segments: const <ButtonSegment<SshAuthMethod>>[
                ButtonSegment<SshAuthMethod>(
                  value: SshAuthMethod.password,
                  label: Text('Password'),
                  icon: Icon(Icons.password),
                ),
                ButtonSegment<SshAuthMethod>(
                  value: SshAuthMethod.privateKey,
                  label: Text('Key'),
                  icon: Icon(Icons.key),
                ),
              ],
              selected: <SshAuthMethod>{_auth},
              onSelectionChanged: (Set<SshAuthMethod> selection) {
                setState(() => _auth = selection.first);
              },
            ),
            const SizedBox(height: 8),
            if (_auth == SshAuthMethod.password)
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock_outline),
                ),
                onSubmitted: (_) => _connect(),
              )
            else ...<Widget>[
              TextField(
                controller: _keyPath,
                decoration: const InputDecoration(
                  labelText: 'Private key file',
                  hintText: '/path/to/id_ed25519',
                  prefixIcon: Icon(Icons.key),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _passphrase,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Key passphrase (optional)',
                  prefixIcon: Icon(Icons.lock_outline),
                ),
                onSubmitted: (_) => _connect(),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Save this connection'),
              subtitle: const Text(
                'The host and the user are kept, the secrets stay in the Keystore.',
              ),
              value: _saveProfile,
              onChanged: widget.store == null
                  ? null
                  : (value) => setState(() => _saveProfile = value),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: colorScheme.error, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _connect,
          icon: const Icon(Icons.terminal_rounded, size: 18),
          label: const Text('Connect'),
        ),
      ],
    );
  }
}
