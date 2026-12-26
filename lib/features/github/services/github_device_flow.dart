import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:json_annotation/json_annotation.dart';

import '../../../core/services/app_http_client.dart';
import '../../../core/utils/json_converters.dart';

part 'github_device_flow.g.dart';

/// The device + user codes returned by GitHub's device flow.
@JsonSerializable(fieldRename: FieldRename.snake, createToJson: false)
class GitHubDeviceCode {
  /// The code the app polls with (never shown to the user).
  final String deviceCode;

  /// The short code the user enters on GitHub.
  final String userCode;

  /// The page the user opens to enter [userCode].
  final String verificationUri;

  /// The minimum seconds between two polls.
  @JsonKey(fromJson: NumToIntConverter.read, defaultValue: 5)
  final int interval;

  /// The seconds until the device code expires.
  @JsonKey(fromJson: NumToIntConverter.read, defaultValue: 900)
  final int expiresIn;

  const GitHubDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.interval,
    required this.expiresIn,
  });

  /// Parses the device code response of GitHub.
  ///
  /// A response without a device code, user code or verification page is
  /// rejected with a [GitHubDeviceFlowException].
  factory GitHubDeviceCode.fromJson(Map<String, dynamic> json) {
    final String? deviceCode = json['device_code'] as String?;
    final String? userCode = json['user_code'] as String?;
    final String? verificationUri = json['verification_uri'] as String?;
    if (deviceCode == null || userCode == null || verificationUri == null) {
      throw const GitHubDeviceFlowException(
        'GitHub returned an incomplete device code response.',
      );
    }
    return _$GitHubDeviceCodeFromJson(json);
  }
}

/// The authenticated GitHub profile.
@JsonSerializable(createToJson: false)
class GitHubUser {
  @JsonKey(defaultValue: '')
  final String login;

  @JsonKey(readValue: _readUserName)
  final String name;

  @JsonKey(defaultValue: '')
  final String email;

  @JsonKey(name: 'avatar_url', defaultValue: '')
  final String avatarUrl;

  const GitHubUser({
    required this.login,
    required this.name,
    required this.email,
    required this.avatarUrl,
  });

  /// Parses the profile response of GitHub.
  factory GitHubUser.fromJson(Map<String, dynamic> json) =>
      _$GitHubUserFromJson(json);
}

/// A failed step of the GitHub device flow. [message] is user facing.
class GitHubDeviceFlowException implements Exception {
  final String message;

  const GitHubDeviceFlowException(this.message);

  @override
  String toString() => message;
}

/// GitHub OAuth device flow used for signing in.
///
/// It needs an OAuth app client id. The id is read from the
/// `GITHUB_CLIENT_ID` compile-time define
/// (`--dart-define=GITHUB_CLIENT_ID=...`) or passed to the constructor.
class GitHubDeviceFlow {
  /// The client id configured at build time, if any.
  static const String configuredClientId = String.fromEnvironment(
    'GITHUB_CLIENT_ID',
  );

  /// Host of the OAuth endpoints.
  static const String oauthHost = 'github.com';

  /// Host of the REST API.
  static const String apiHost = 'api.github.com';

  final String clientId;
  final AppHttpClient _client;

  GitHubDeviceFlow({String? clientId, AppHttpClient? client})
    : clientId = clientId ?? configuredClientId,
      _client = client ?? const RustAppHttpClient();

  /// Whether an OAuth client id is configured.
  bool get isConfigured => clientId.isNotEmpty;

  /// Ask GitHub for a device code and the user code to display.
  Future<GitHubDeviceCode> requestDeviceCode({
    String scope = 'repo user',
  }) async {
    if (clientId.isEmpty) {
      throw const GitHubDeviceFlowException(
        'No GitHub OAuth client id is configured. Set it with '
        '--dart-define=GITHUB_CLIENT_ID=... or use a personal access token.',
      );
    }
    final AppHttpResponse response = await _client.post(
      Uri.https(oauthHost, '/login/device/code'),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'client_id': clientId, 'scope': scope}),
    );
    if (response.statusCode != 200) {
      throw GitHubDeviceFlowException(
        'GitHub refused the device code request (HTTP ${response.statusCode}).',
      );
    }
    final Map<String, dynamic> json =
        jsonDecode(response.body) as Map<String, dynamic>;
    return GitHubDeviceCode.fromJson(json);
  }

  /// Poll GitHub until the user authorized the app.
  ///
  /// Returns the access token, or `null` when the code expired, the user
  /// denied the request, or [cancel] completed. Polls at [interval] (the
  /// server interval by default), backing off when GitHub answers `slow_down`,
  /// until [timeout].
  Future<String?> pollAccessToken(
    GitHubDeviceCode code, {
    Duration? timeout,
    Future<void> Function(Duration)? delay,
    Future<void>? cancel,
  }) async {
    final DateTime deadline = clock.now().add(
      timeout ?? Duration(seconds: code.expiresIn),
    );
    int interval = code.interval;
    final Future<void> Function(Duration) wait =
        delay ?? ((Duration d) => Future<void>.delayed(d));
    bool cancelled = false;
    if (cancel != null) {
      // The listener is registered before Future.any below, so `cancelled` is
      // already set when the race is decided by the cancel future.
      cancel.then((_) => cancelled = true);
    }

    while (clock.now().isBefore(deadline)) {
      if (cancel == null) {
        await wait(Duration(seconds: interval));
      } else {
        await Future.any<void>([wait(Duration(seconds: interval)), cancel]);
        if (cancelled) return null;
      }
      if (!clock.now().isBefore(deadline)) break;

      final AppHttpResponse response = await _client.post(
        Uri.https(oauthHost, '/login/oauth/access_token'),
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'client_id': clientId,
          'device_code': code.deviceCode,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        }),
      );
      if (response.statusCode != 200) {
        throw GitHubDeviceFlowException(
          'GitHub refused the token request (HTTP ${response.statusCode}).',
        );
      }
      final Map<String, dynamic> json =
          jsonDecode(response.body) as Map<String, dynamic>;
      final String? token = json['access_token'] as String?;
      if (token != null && token.isNotEmpty) return token;

      switch (json['error'] as String?) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval += 5;
          continue;
        case 'expired_token':
          return null;
        case 'access_denied':
          return null;
        default:
          throw GitHubDeviceFlowException(
            'GitHub login failed: ${json['error'] ?? 'unknown error'}',
          );
      }
    }
    return null;
  }

  /// Load the profile of an authenticated user.
  Future<GitHubUser> fetchUser(String token) async {
    final AppHttpResponse response = await _client.get(
      Uri.https(apiHost, '/user'),
      headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'RustDroid',
      },
    );
    if (response.statusCode != 200) {
      throw GitHubDeviceFlowException(
        'Could not load the GitHub profile (HTTP ${response.statusCode}).',
      );
    }
    final Map<String, dynamic> json =
        jsonDecode(response.body) as Map<String, dynamic>;
    final user = GitHubUser.fromJson(json);
    String email = user.email;
    if (email.isEmpty) {
      email = await _fetchPrimaryEmail(token) ?? '';
    }
    return GitHubUser(
      login: user.login,
      name: user.name,
      email: email,
      avatarUrl: user.avatarUrl,
    );
  }

  Future<String?> _fetchPrimaryEmail(String token) async {
    try {
      final AppHttpResponse response = await _client.get(
        Uri.https(apiHost, '/user/emails'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'RustDroid',
        },
      );
      if (response.statusCode != 200) return null;
      final List<dynamic> json = jsonDecode(response.body) as List<dynamic>;
      for (final dynamic entry in json) {
        final Map<String, dynamic> email = entry as Map<String, dynamic>;
        if (email['primary'] == true) {
          return _UserEmailJson.fromJson(email).email;
        }
      }
      if (json.isNotEmpty) {
        return _UserEmailJson.fromJson(json.first as Map<String, dynamic>)
            .email;
      }
    } catch (_) {}
    return null;
  }
}

/// Reads the login fallback of a GitHub profile.
///
/// The name of the profile is the published name, or the login when GitHub
/// omits it.
Object? _readUserName(Map<dynamic, dynamic> json, String key) {
  return (json['name'] as String?) ?? (json['login'] as String? ?? '');
}

/// The email entry of the `/user/emails` response.
///
/// The `primary` flag is checked on the raw map, so only the email itself is
/// parsed here.
@JsonSerializable(createToJson: false)
class _UserEmailJson {
  final String? email;

  const _UserEmailJson({required this.email});

  factory _UserEmailJson.fromJson(Map<String, dynamic> json) =>
      _$UserEmailJsonFromJson(json);
}
