import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/github/services/github_device_flow.dart';

import '../../helpers/fake_app_http_client.dart';

void main() {
  group('GitHubDeviceFlow', () {
    test('requestDeviceCode parses the GitHub response', () async {
      final client = FakeAppHttpClient((request) async {
        expect(request.url.host, 'github.com');
        expect(request.url.path, '/login/device/code');
        final body = jsonDecode(request.body!) as Map<String, dynamic>;
        expect(body['client_id'], 'test-client');
        expect(body['scope'], 'repo user');
        return fakeHttpResponse(
          jsonEncode({
            'device_code': 'device-123',
            'user_code': 'ABCD-1234',
            'verification_uri': 'https://github.com/login/device',
            'interval': 5,
            'expires_in': 900,
          }),
          200,
        );
      });
      final flow = GitHubDeviceFlow(clientId: 'test-client', client: client);

      final code = await flow.requestDeviceCode();

      expect(code.deviceCode, 'device-123');
      expect(code.userCode, 'ABCD-1234');
      expect(code.verificationUri, 'https://github.com/login/device');
      expect(code.interval, 5);
      expect(code.expiresIn, 900);
    });

    test('requestDeviceCode without a client id fails with guidance', () {
      final flow = GitHubDeviceFlow(
        clientId: '',
        client: FakeAppHttpClient((_) async {
          fail('no request must be sent');
        }),
      );

      expect(flow.isConfigured, isFalse);
      expect(
        () => flow.requestDeviceCode(),
        throwsA(
          isA<GitHubDeviceFlowException>().having(
            (e) => e.message,
            'message',
            contains('GITHUB_CLIENT_ID'),
          ),
        ),
      );
    });

    test(
      'pollAccessToken waits through pending and returns the token',
      () async {
        int calls = 0;
        final client = FakeAppHttpClient((request) async {
          calls++;
          expect(request.url.path, '/login/oauth/access_token');
          final body = jsonDecode(request.body!) as Map<String, dynamic>;
          expect(
            body['grant_type'],
            'urn:ietf:params:oauth:grant-type:device_code',
          );
          if (calls == 1) {
            return fakeHttpResponse(
              jsonEncode({'error': 'authorization_pending'}),
              200,
            );
          }
          return fakeHttpResponse(jsonEncode({'access_token': 'ghu_token'}), 200);
        });
        final flow = GitHubDeviceFlow(clientId: 'test-client', client: client);
        const code = GitHubDeviceCode(
          deviceCode: 'device-123',
          userCode: 'ABCD-1234',
          verificationUri: 'https://github.com/login/device',
          interval: 5,
          expiresIn: 900,
        );

        final delays = <Duration>[];
        final token = await flow.pollAccessToken(
          code,
          delay: (d) async => delays.add(d),
        );

        expect(token, 'ghu_token');
        expect(calls, 2);
        expect(delays.length, 2);
      },
    );

    test('pollAccessToken backs off after slow_down', () async {
      int calls = 0;
      final client = FakeAppHttpClient((request) async {
        calls++;
        if (calls == 1) {
          return fakeHttpResponse(jsonEncode({'error': 'slow_down'}), 200);
        }
        return fakeHttpResponse(jsonEncode({'access_token': 'ghu_token'}), 200);
      });
      final flow = GitHubDeviceFlow(clientId: 'test-client', client: client);
      const code = GitHubDeviceCode(
        deviceCode: 'device-123',
        userCode: 'ABCD-1234',
        verificationUri: 'https://github.com/login/device',
        interval: 5,
        expiresIn: 900,
      );

      final delays = <Duration>[];
      final token = await flow.pollAccessToken(
        code,
        delay: (d) async => delays.add(d),
      );

      expect(token, 'ghu_token');
      expect(delays.first, const Duration(seconds: 5));
      expect(delays.last, const Duration(seconds: 10));
    });

    test('pollAccessToken returns null when the code expired', () async {
      final client = FakeAppHttpClient(
        (_) async => fakeHttpResponse(jsonEncode({'error': 'expired_token'}), 200),
      );
      final flow = GitHubDeviceFlow(clientId: 'test-client', client: client);
      const code = GitHubDeviceCode(
        deviceCode: 'device-123',
        userCode: 'ABCD-1234',
        verificationUri: 'https://github.com/login/device',
        interval: 5,
        expiresIn: 900,
      );

      final token = await flow.pollAccessToken(code, delay: (_) async {});

      expect(token, isNull);
    });

    test('pollAccessToken stops polling when it is cancelled', () async {
      final cancel = Completer<void>();
      int calls = 0;
      final client = FakeAppHttpClient((request) async {
        calls++;
        // The dialog is closed while the first poll is in flight.
        cancel.complete();
        return fakeHttpResponse(
          jsonEncode({'error': 'authorization_pending'}),
          200,
        );
      });
      final flow = GitHubDeviceFlow(clientId: 'test-client', client: client);
      const code = GitHubDeviceCode(
        deviceCode: 'device-123',
        userCode: 'ABCD-1234',
        verificationUri: 'https://github.com/login/device',
        interval: 5,
        expiresIn: 900,
      );

      final token = await flow.pollAccessToken(
        code,
        delay: (_) async {},
        cancel: cancel.future,
      );

      expect(token, isNull);
      // The poll after the cancellation was not sent.
      expect(calls, 1);
    });

    test(
      'fetchUser returns the profile and falls back to the emails',
      () async {
        final client = FakeAppHttpClient((request) async {
          if (request.url.path == '/user') {
            expect(request.headers['Authorization'], 'Bearer token');
            return fakeHttpResponse(
              jsonEncode({
                'login': 'octocat',
                'name': 'The Octocat',
                'email': '',
              }),
              200,
            );
          }
          expect(request.url.path, '/user/emails');
          return fakeHttpResponse(
            jsonEncode([
              {'email': 'secondary@example.com', 'primary': false},
              {'email': 'octocat@example.com', 'primary': true},
            ]),
            200,
          );
        });
        final flow = GitHubDeviceFlow(clientId: 'test-client', client: client);

        final user = await flow.fetchUser('token');

        expect(user.login, 'octocat');
        expect(user.name, 'The Octocat');
        expect(user.email, 'octocat@example.com');
      },
    );
  });
}
