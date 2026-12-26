import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/http_client.dart';
import '../../../src/rust/http/rest.dart';

/// The HTTP methods offered by the request editor, with their editor spelling.
const Map<HttpMethod, String> _methodLabels = <HttpMethod, String>{
  HttpMethod.get_: 'GET',
  HttpMethod.post: 'POST',
  HttpMethod.put: 'PUT',
  HttpMethod.patch: 'PATCH',
  HttpMethod.delete: 'DELETE',
  HttpMethod.head: 'HEAD',
  HttpMethod.options: 'OPTIONS',
};

class _SavedRequest {
  const _SavedRequest({
    required this.method,
    required this.url,
    required this.headers,
    this.body,
  });

  final HttpMethod method;
  final String url;
  final List<HttpHeader> headers;
  final String? body;
}

class _HeaderRow {
  _HeaderRow({String name = '', String value = ''})
    : name = TextEditingController(text: name),
      value = TextEditingController(text: value);

  final TextEditingController name;
  final TextEditingController value;

  void dispose() {
    name.dispose();
    value.dispose();
  }
}

/// REST API testing workspace backed by the Rust `reqwest` client.
///
/// Uses a two-row composer so the full URL stays readable on narrow phones,
/// paired with tabbed request/response panes and a History bottom sheet.
class RestClientPage extends StatefulWidget {
  const RestClientPage({super.key, this.executeRequest});

  /// Optional request executor seam for widget tests.
  ///
  /// Defaults to the Rust core `executeHttpRequest` call when `null`.
  final Future<HttpResponseData> Function(HttpRequestSpec request)?
  executeRequest;

  @override
  State<RestClientPage> createState() => _RestClientPageState();
}

class _RestClientPageState extends State<RestClientPage> {
  HttpMethod _method = HttpMethod.get_;
  final TextEditingController _urlController = TextEditingController(
    text: 'https://api.github.com/zen',
  );
  final TextEditingController _bodyController = TextEditingController();
  final List<_HeaderRow> _headers = <_HeaderRow>[
    _HeaderRow(name: 'Accept', value: 'application/json'),
  ];

  int _requestTab = 0; // 0 = Headers, 1 = Body
  int _responseTab = 0; // 0 = Body, 1 = Headers
  bool _sending = false;
  HttpResponseData? _response;
  String? _error;
  final List<_SavedRequest> _history = <_SavedRequest>[];

  @override
  void dispose() {
    _urlController.dispose();
    _bodyController.dispose();
    for (final row in _headers) {
      row.dispose();
    }
    super.dispose();
  }

  bool get _hasBody => _method != HttpMethod.get_ && _method != HttpMethod.head;

  List<HttpHeader> get _headerValues => _headers
      .where((row) => row.name.text.trim().isNotEmpty)
      .map(
        (row) => HttpHeader(
          name: row.name.text.trim(),
          value: row.value.text.trim(),
        ),
      )
      .toList();

  Color _methodColor(BuildContext context, HttpMethod method) {
    final semantics = context.semantics;
    return switch (method) {
      HttpMethod.get_ || HttpMethod.head => semantics.success,
      HttpMethod.post => Theme.of(context).colorScheme.primary,
      HttpMethod.put || HttpMethod.patch => semantics.warning,
      HttpMethod.delete => semantics.error,
      HttpMethod.options => semantics.purple,
    };
  }

  Future<void> _send() async {
    final url = _urlController.text.trim();
    if (url.isEmpty || _sending) return;

    setState(() {
      _sending = true;
      _error = null;
      _response = null;
    });

    try {
      final request = HttpRequestSpec(
        method: _method,
        url: url,
        headers: _headerValues,
        body: _hasBody && _bodyController.text.isNotEmpty
            ? _bodyController.text
            : null,
      );
      final response =
          await (widget.executeRequest?.call(request) ??
              executeHttpRequest(request: request));
      if (!mounted) return;
      setState(() {
        _response = response;
        _responseTab = 0;
        _remember(
          _SavedRequest(
            method: request.method,
            url: request.url,
            headers: request.headers,
            body: request.body,
          ),
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'The request failed: $error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _remember(_SavedRequest request) {
    _history.removeWhere(
      (saved) =>
          saved.method == request.method &&
          saved.url == request.url &&
          saved.body == request.body,
    );
    _history.insert(0, request);
    if (_history.length > 20) _history.removeLast();
  }

  void _restore(_SavedRequest request) {
    setState(() {
      _method = request.method;
      _urlController.text = request.url;
      _bodyController.text = request.body ?? '';
      for (final row in _headers) {
        row.dispose();
      }
      _headers
        ..clear()
        ..addAll(
          request.headers.isEmpty
              ? <_HeaderRow>[_HeaderRow()]
              : request.headers.map(
                  (h) => _HeaderRow(name: h.name, value: h.value),
                ),
        );
      _response = null;
      _error = null;
    });
  }

  void _openHistorySheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetHeader(
                title: 'Request History',
                subtitle: '${_history.length} saved',
                trailing: _history.isEmpty
                    ? null
                    : TextButton(
                        onPressed: () {
                          setState(() => _history.clear());
                          Navigator.pop(ctx);
                        },
                        child: const Text('Clear'),
                      ),
              ),
              if (_history.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: AppEmptyState(
                    icon: Icons.history_rounded,
                    title: 'No requests yet',
                    subtitle: 'Sent requests appear here for quick replay.',
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _history.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (ctx, index) {
                      final req = _history[index];
                      return ListTile(
                        leading: SizedBox(
                          width: 52,
                          child: Text(
                            _methodLabels[req.method]!,
                            style: monoStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _methodColor(ctx, req.method),
                            ),
                          ),
                        ),
                        title: Text(
                          req.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(fontSize: 12),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _restore(req);
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyResponseBody(String body) async {
    await Clipboard.setData(ClipboardData(text: _prettyBody(body)));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Response copied.')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('REST Tester'),
        actions: [
          IconButton(
            tooltip: 'History',
            icon: Badge(
              isLabelVisible: _history.isNotEmpty,
              smallSize: 7,
              child: const Icon(Icons.history_rounded, size: 20),
            ),
            onPressed: _openHistorySheet,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildComposer(context),
          const SizedBox(height: 12),
          _buildRequestOptions(context),
          const SizedBox(height: 12),
          _buildResponseCard(context),
        ],
      ),
    );
  }

  Widget _buildComposer(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final methodColor = _methodColor(context, _method);

    return AppGroupedCard(
      padding: const EdgeInsets.all(12),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<HttpMethod>(
                      value: _method,
                      isDense: true,
                      style: monoStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: methodColor,
                      ),
                      items: _methodLabels.entries
                          .map(
                            (entry) => DropdownMenuItem<HttpMethod>(
                              value: entry.key,
                              child: Text(
                                entry.value,
                                style: monoStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: _methodColor(context, entry.key),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (method) {
                        if (method == null) return;
                        setState(() {
                          _method = method;
                          if (_hasBody) _requestTab = 1;
                        });
                      },
                    ),
                  ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 15),
                  label: const Text('Send'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _urlController,
              builder: (context, value, _) => TextField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                style: monoStyle(fontSize: 12.5),
                onSubmitted: (_) => unawaited(_send()),
                decoration: InputDecoration(
                  hintText: 'https://example.com/api',
                  suffixIcon: value.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 16),
                          tooltip: 'Clear URL',
                          onPressed: _urlController.clear,
                        )
                      : null,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRequestOptions(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AppGroupedCard(
      dividerIndent: 0,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              _TabButton(
                label: 'Headers (${_headerValues.length})',
                selected: _requestTab == 0,
                onTap: () => setState(() => _requestTab = 0),
              ),
              if (_hasBody)
                _TabButton(
                  label: 'Body',
                  selected: _requestTab == 1,
                  onTap: () => setState(() => _requestTab = 1),
                ),
            ],
          ),
        ),
        if (_requestTab == 0 || !_hasBody)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < _headers.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _headers[i].name,
                            style: monoStyle(fontSize: 12),
                            decoration: const InputDecoration(hintText: 'Name'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _headers[i].value,
                            style: monoStyle(fontSize: 12),
                            decoration: const InputDecoration(
                              hintText: 'Value',
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 16),
                          tooltip: 'Remove header',
                          color: colorScheme.onSurfaceVariant,
                          onPressed: () {
                            setState(() => _headers.removeAt(i).dispose());
                          },
                        ),
                      ],
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => setState(() => _headers.add(_HeaderRow())),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add header'),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _bodyController,
              minLines: 4,
              maxLines: 10,
              style: monoStyle(fontSize: 12),
              decoration: const InputDecoration(hintText: '{"key": "value"}'),
            ),
          ),
      ],
    );
  }

  Widget _buildResponseCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final error = _error;
    final response = _response;

    if (error != null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.error.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                error,
                style: TextStyle(
                  color: colorScheme.onErrorContainer,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_sending) {
      return const AppGroupedCard(
        padding: EdgeInsets.all(24),
        children: [Center(child: CircularProgressIndicator(strokeWidth: 2))],
      );
    }

    if (response == null) {
      return const AppGroupedCard(
        padding: EdgeInsets.symmetric(vertical: 28),
        children: [
          AppEmptyState(
            icon: Icons.http_rounded,
            title: 'Send a request to see the response.',
            subtitle: 'Enter a URL above and tap Send.',
          ),
        ],
      );
    }

    final tone = response.status < 300
        ? AppBadgeTone.success
        : response.status < 400
        ? AppBadgeTone.warning
        : AppBadgeTone.error;

    return AppGroupedCard(
      dividerIndent: 0,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              AppStatusBadge(
                '${response.status} ${response.statusText}',
                tone: tone,
              ),
              const Spacer(),
              Text(
                '${response.elapsedMs} ms · ${_formatBytes(response.bodySize)}'
                '${response.truncated ? ' · truncated' : ''}',
                style: monoStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              _TabButton(
                label: 'Body',
                selected: _responseTab == 0,
                onTap: () => setState(() => _responseTab = 0),
              ),
              _TabButton(
                label: 'Headers (${response.headers.length})',
                selected: _responseTab == 1,
                onTap: () => setState(() => _responseTab = 1),
              ),
              const Spacer(),
              if (_responseTab == 0)
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  tooltip: 'Copy body',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => unawaited(_copyResponseBody(response.body)),
                ),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          color: colorScheme.surfaceContainerLowest,
          padding: const EdgeInsets.all(12),
          child: _responseTab == 0
              ? SelectableText(
                  _prettyBody(response.body),
                  style: monoStyle(fontSize: 12, height: 1.45),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final header in response.headers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 132,
                              child: Text(
                                header.name,
                                style: monoStyle(
                                  fontSize: 11,
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                header.value,
                                style: monoStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  String _prettyBody(String body) {
    final trimmed = body.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        return const JsonEncoder.withIndent('  ').convert(jsonDecode(trimmed));
      } catch (_) {}
    }
    return body;
  }

  String _formatBytes(BigInt bytes) {
    final value = bytes.toInt();
    if (value < 1024) return '$value B';
    if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KiB';
    return '${(value / (1024 * 1024)).toStringAsFixed(1)} MiB';
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? colorScheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
