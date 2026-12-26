import 'dart:convert';

import 'package:rustdroid/core/services/app_http_client.dart';
import 'package:rustdroid/src/rust/http/rest.dart';

/// Request snapshot passed to [FakeAppHttpClient] handlers in unit tests.
class FakeHttpRequest {
  const FakeHttpRequest({
    required this.method,
    required this.url,
    required this.headers,
    this.body,
    this.followRedirects = true,
    this.timeout,
    this.maxResponseBytes,
    this.rejectOversized = false,
  });

  final HttpMethod method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;
  final bool followRedirects;
  final Duration? timeout;
  final int? maxResponseBytes;
  final bool rejectOversized;

  String get methodName => switch (method) {
    HttpMethod.get_ => 'GET',
    HttpMethod.post => 'POST',
    HttpMethod.put => 'PUT',
    HttpMethod.patch => 'PATCH',
    HttpMethod.delete => 'DELETE',
    HttpMethod.head => 'HEAD',
    HttpMethod.options => 'OPTIONS',
  };
}

typedef FakeHttpHandler =
    Future<AppHttpResponse> Function(FakeHttpRequest request);

/// Lightweight handler-based fake replacing `package:http/testing.dart`'s
/// `MockClient`.
class FakeAppHttpClient extends AppHttpClient {
  FakeAppHttpClient(this._handler);

  final FakeHttpHandler _handler;

  @override
  Future<AppHttpResponse> send({
    required HttpMethod method,
    required Uri uri,
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    Duration? timeout,
    int? maxResponseBytes,
    bool rejectOversized = false,
  }) async {
    final request = FakeHttpRequest(
      method: method,
      url: uri,
      headers: headers,
      body: body,
      followRedirects: followRedirects,
      timeout: timeout,
      maxResponseBytes: maxResponseBytes,
      rejectOversized: rejectOversized,
    );
    final response = await _handler(request);
    if (rejectOversized &&
        maxResponseBytes != null &&
        utf8.encode(response.body).length > maxResponseBytes) {
      throw AppHttpClientException(
        'Response exceeded maximum size of $maxResponseBytes bytes',
        uri,
      );
    }
    return response;
  }
}

/// Convenience helper matching `http.Response(body, statusCode, headers: ...)`
/// so tests stay compact.
AppHttpResponse fakeHttpResponse(
  String body,
  int statusCode, {
  Map<String, String> headers = const <String, String>{},
}) => AppHttpResponse(statusCode: statusCode, body: body, headers: headers);
