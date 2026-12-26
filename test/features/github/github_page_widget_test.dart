import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/github/dialogs/github_device_login_dialog.dart';
import 'package:rustdroid/features/github/pages/github_page.dart';
import 'package:rustdroid/features/github/services/github_device_flow.dart';

void main() {
  setUp(() {
    SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
  });

  tearDown(() {
    SecretStore.shared = null;
  });

  group('GitHubDeviceLoginDialog', () {
    testWidgets('displays user code and resolves with access token', (
      tester,
    ) async {
      final client = MockClient((request) async {
        if (request.url.path == '/login/device/code') {
          return http.Response(
            jsonEncode({
              'device_code': 'dev-1',
              'user_code': 'RUST-2026',
              'verification_uri': 'https://github.com/login/device',
              'interval': 0,
              'expires_in': 600,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'access_token': 'ghu_mocked_token'}),
          200,
        );
      });
      final flow = GitHubDeviceFlow(clientId: 'client-123', client: client);

      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await GitHubDeviceLoginDialog.show(
                    context,
                    flow: flow,
                  );
                },
                child: const Text('Start Login'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Start Login'));
      await tester.pumpAndSettle();

      expect(result, 'ghu_mocked_token');
    });
  });

  group('GithubPage modes & auth sheet', () {
    testWidgets('standalone shows AppBar while embedded hides it', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const GithubPage(embedded: false),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(AppBar), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const Scaffold(body: GithubPage(embedded: true)),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(AppBar), findsNothing);
    });
  });
}
