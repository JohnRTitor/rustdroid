import 'dart:async';
import 'dart:io';

import '../../src/rust/api/http_client.dart';
import '../../src/rust/http/rest.dart';

/// Error thrown when an HTTP request fails inside the Rust `reqwest` layer.
class AppHttpClientException implements Exception {
  AppHttpClientException(this.message, [this.uri]);

  final String message;
  final Uri? uri;

  @override
  String toString() =>
      uri == null ? message : 'AppHttpClientException: $message, uri=$uri';
}

/// Response returned by [AppHttpClient].
class AppHttpResponse {
  AppHttpResponse({
    required this.statusCode,
    required this.body,
    Map<String, String> headers = const <String, String>{},
    this.reasonPhrase = '',
    this.truncated = false,
  }) : headers = Map<String, String>.unmodifiable(headers);

  /// Creates a response from Rust's [HttpResponseData].
  factory AppHttpResponse.fromRust(HttpResponseData data) {
    final map = <String, String>{};
    for (final header in data.headers) {
      map[header.name] = header.value;
    }
    return AppHttpResponse(
      statusCode: data.status,
      body: data.body,
      headers: map,
      reasonPhrase: data.statusText,
      truncated: data.truncated,
    );
  }

  final int statusCode;
  final String body;
  final Map<String, String> headers;
  final String reasonPhrase;
  final bool truncated;

  /// Case-insensitive header lookup (replacing `package:http_parser`).
  String? header(String name) {
    final needle = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == needle) return entry.value;
    }
    return null;
  }
}

/// Minimal injectable HTTP client abstraction backed by Rust `reqwest`.
///
/// Using this interface keeps every network call in the app on the single
/// Rust `reqwest` + `rustls` + bundled-CA stack while allowing unit tests to
/// inject a lightweight fake without depending on `package:http`.
abstract class AppHttpClient {
  const AppHttpClient();

  /// Executes an HTTP request.
  Future<AppHttpResponse> send({
    required HttpMethod method,
    required Uri uri,
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    Duration? timeout,
    int? maxResponseBytes,
    bool rejectOversized = false,
  });

  /// Sends a `GET` request.
  Future<AppHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    bool followRedirects = true,
    Duration? timeout,
    int? maxResponseBytes,
    bool rejectOversized = false,
  }) => send(
    method: HttpMethod.get_,
    uri: uri,
    headers: headers,
    followRedirects: followRedirects,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    rejectOversized: rejectOversized,
  );

  /// Sends a `POST` request.
  Future<AppHttpResponse> post(
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    Duration? timeout,
    int? maxResponseBytes,
    bool rejectOversized = false,
  }) => send(
    method: HttpMethod.post,
    uri: uri,
    headers: headers,
    body: body,
    followRedirects: followRedirects,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    rejectOversized: rejectOversized,
  );

  /// Sends a request with retries on transient status codes (429 / 5xx) and
  /// network errors.
  Future<AppHttpResponse> sendWithRetry({
    required HttpMethod method,
    required Uri uri,
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    Duration? timeout,
    int? maxResponseBytes,
    bool rejectOversized = false,
    int retries = 2,
    Duration initialDelay = const Duration(milliseconds: 250),
  }) async {
    var attempt = 0;
    while (true) {
      try {
        final response = await send(
          method: method,
          uri: uri,
          headers: headers,
          body: body,
          followRedirects: followRedirects,
          timeout: timeout,
          maxResponseBytes: maxResponseBytes,
          rejectOversized: rejectOversized,
        );
        final shouldRetry =
            response.statusCode == 429 || response.statusCode >= 500;
        if (!shouldRetry || attempt >= retries) {
          return response;
        }
      } on AppHttpClientException {
        if (attempt >= retries) rethrow;
      } on SocketException {
        if (attempt >= retries) rethrow;
      } on TimeoutException {
        if (attempt >= retries) rethrow;
      }

      final delay = initialDelay * (1 << attempt);
      attempt++;
      await Future<void>.delayed(delay);
    }
  }

  /// Releases any resources held by the client (no-op for the shared Rust
  /// client).
  void close() {}
}

/// Production [AppHttpClient] delegating every call to Rust's shared `reqwest`
/// client through `executeHttpRequest`.
class RustAppHttpClient extends AppHttpClient {
  const RustAppHttpClient();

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
    final spec = HttpRequestSpec(
      method: method,
      url: uri.toString(),
      headers: headers.entries
          .map((e) => HttpHeader(name: e.key, value: e.value))
          .toList(growable: false),
      body: body,
      followRedirects: followRedirects,
      timeoutMs: timeout == null ? null : BigInt.from(timeout.inMilliseconds),
      maxResponseBytes: maxResponseBytes == null
          ? null
          : BigInt.from(maxResponseBytes),
      rejectOversized: rejectOversized,
    );
    try {
      final data = await executeHttpRequest(request: spec);
      return AppHttpResponse.fromRust(data);
    } catch (error) {
      throw AppHttpClientException('$error', uri);
    }
  }
}
