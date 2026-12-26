import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/terminal/dialogs/ssh_connect_dialog.dart';
import 'package:rustdroid/features/terminal/models/ssh_target.dart';

void main() {
  group('SshConnectDialog', () {
    /// Pumps a page whose button opens the dialog and returns a getter of
    /// its result.
    Future<SshConnection? Function()> pumpOpener(WidgetTester tester) async {
      SshConnection? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () async {
                  result = await SshConnectDialog.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('returns a password connection', (WidgetTester tester) async {
      final read = await pumpOpener(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'Host'),
        'example.com',
      );
      await tester.enterText(find.widgetWithText(TextField, 'User'), 'dev');
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'hunter2',
      );
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      final SshConnection? connection = read();
      expect(connection, isNotNull);
      expect(connection!.target.host, 'example.com');
      expect(connection.target.port, 22);
      expect(connection.target.username, 'dev');
      expect(connection.target.authMethod, SshAuthMethod.password);
      expect(connection.password, 'hunter2');
      expect(connection.passphrase, isNull);
    });

    testWidgets('returns a key connection', (WidgetTester tester) async {
      final read = await pumpOpener(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'Host'),
        'example.com',
      );
      await tester.enterText(find.widgetWithText(TextField, 'User'), 'dev');
      await tester.tap(find.text('Key'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Private key file'),
        '/keys/id_ed25519',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Key passphrase (optional)'),
        'secret',
      );
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      final SshConnection? connection = read();
      expect(connection, isNotNull);
      expect(connection!.target.authMethod, SshAuthMethod.privateKey);
      expect(connection.target.privateKeyPath, '/keys/id_ed25519');
      expect(connection.password, isNull);
      expect(connection.passphrase, 'secret');
    });

    testWidgets('refuses an incomplete form', (WidgetTester tester) async {
      final read = await pumpOpener(tester);

      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(read(), isNull);
      expect(find.text('Enter the host of the server.'), findsOneWidget);
    });
  });
}
