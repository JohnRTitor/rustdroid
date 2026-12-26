import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/hub/pages/hub_page.dart';
import 'package:rustdroid/features/templates/controllers/template_hub_controller.dart';

class _StubTemplates extends TemplateHubController {
  @override
  Future<void> loadTemplates({bool force = false}) async {
    state = state.copyWith(isLoading: false);
  }
}

void main() {
  setUp(() {
    SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
  });

  tearDown(() {
    SecretStore.shared = null;
  });

  group('HubPage', () {
    testWidgets(
      'switches between embedded Templates and GitHub without nested AppBar',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              templateHubControllerProvider.overrideWith(_StubTemplates.new),
            ],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const HubPage(),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Hub'), findsOneWidget);
        // Only Hub's own AppBar exists — embedded children omit theirs.
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.text('Templates'), findsOneWidget);
        expect(find.text('GitHub'), findsOneWidget);

        await tester.tap(find.text('GitHub'));
        await tester.pump();
        expect(find.byType(AppBar), findsOneWidget);
      },
    );
  });
}
