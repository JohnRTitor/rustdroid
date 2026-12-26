import 'dart:async';

import 'package:async/async.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/github_device_flow.dart';

/// GitHub OAuth device-flow login dialog.
///
/// It requests a device code, shows the user code and the verification page,
/// and polls GitHub until the user authorized the app. Resolves to the access
/// token or `null` when the flow was cancelled, denied or expired.
class GitHubDeviceLoginDialog extends StatefulWidget {
  final GitHubDeviceFlow flow;

  const GitHubDeviceLoginDialog({super.key, required this.flow});

  static Future<String?> show(BuildContext context, {GitHubDeviceFlow? flow}) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) =>
          GitHubDeviceLoginDialog(flow: flow ?? GitHubDeviceFlow()),
    );
  }

  @override
  State<GitHubDeviceLoginDialog> createState() =>
      _GitHubDeviceLoginDialogState();
}

class _GitHubDeviceLoginDialogState extends State<GitHubDeviceLoginDialog> {
  GitHubDeviceCode? _code;
  String? _error;

  /// The polling run, cancelled when the dialog is closed or restarted.
  CancelableOperation<String?>? _polling;

  /// Completed when [_polling] is cancelled, which stops the poll loop after
  /// the current wait instead of leaving it running in the background.
  Completer<void>? _cancelPolling;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _polling?.cancel();
    final Completer<void>? cancel = _cancelPolling;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    super.dispose();
  }

  Future<void> _start() async {
    _polling?.cancel();
    final Completer<void> cancel = _cancelPolling = Completer<void>();
    setState(() {
      _error = null;
      _code = null;
    });
    try {
      final code = await widget.flow.requestDeviceCode();
      if (!mounted || cancel.isCompleted) return;
      setState(() => _code = code);

      final polling = _polling = CancelableOperation<String?>.fromFuture(
        widget.flow.pollAccessToken(code, cancel: cancel.future),
        onCancel: () {
          if (!cancel.isCompleted) cancel.complete();
        },
      );
      final token = await polling.valueOrCancellation();
      if (!mounted || polling.isCanceled) return;
      if (token == null) {
        setState(() => _error = 'The code expired or the request was denied.');
        return;
      }
      Navigator.of(context).pop(token);
    } catch (error) {
      if (mounted && !cancel.isCompleted) {
        setState(() => _error = error.toString());
      }
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
  }

  /// Opens [url] in the external browser, falling back to the clipboard when
  /// no browser can handle it.
  ///
  /// Only an `https` URL of GitHub is launched: the verification page is
  /// trusted today, but a compromised response must not be able to dispatch
  /// an arbitrary scheme through the launcher.
  Future<void> _open(String url) async {
    final Uri? uri = Uri.tryParse(url);
    final bool trusted =
        uri != null &&
        uri.scheme == 'https' &&
        (uri.host == 'github.com' || uri.host.endsWith('.github.com'));
    if (trusted) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Fall through to the clipboard.
      }
    }
    if (mounted) _copy(url);
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.login_rounded),
          SizedBox(width: 10),
          Text('Sign in to GitHub'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ] else if (code == null)
            const Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Text('Contacting GitHub…'),
              ],
            )
          else ...[
            Text(
              'Open ${code.verificationUri} and enter this code:',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SelectableText(
                  code.userCode,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 4,
                    fontFamily: 'monospace',
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  tooltip: 'Copy the code',
                  onPressed: () => _copy(code.userCode),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    code.verificationUri,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  tooltip: 'Open in the browser',
                  onPressed: () => _open(code.verificationUri),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Text('Waiting for authorization…'),
              ],
            ),
          ],
        ],
      ),
      actions: [
        if (_error != null)
          FilledButton.tonal(onPressed: _start, child: const Text('Retry')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
