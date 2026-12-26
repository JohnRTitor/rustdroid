import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/rest_client/pages/rest_client_page.dart';
import 'package:rustdroid/src/rust/http/rest.dart';

import '../../helpers/toast_test_helper.dart';

HttpResponseData _fakeResponse({
  int status = 200,
  String statusText = 'OK',
  String body = '{"ok":true}',
  List<HttpHeader> headers = const <HttpHeader>[
    HttpHeader(name: 'content-type', value: 'application/json'),
  ],
}) {
  return HttpResponseData(
    status: status,
    statusText: statusText,
    headers: headers,
    body: body,
    bodySize: BigInt.from(body.length),
    elapsedMs: BigInt.from(42),
    truncated: false,
  );
}

void main() {
  group('RestClientPage', () {
    testWidgets('renders the request editor and the empty response', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: RestClientPage()));

      expect(find.text('REST Tester'), findsOneWidget);
      expect(find.text('GET'), findsOneWidget);
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('Send a request to see the response.'), findsOneWidget);
      // A GET carries no body field.
      expect(find.text('Body'), findsNothing);
    });

    testWidgets('shows the body field for a method with a body', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: RestClientPage()));

      await tester.tap(find.text('GET'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('POST').last);
      await tester.pumpAndSettle();

      expect(find.text('POST'), findsOneWidget);
      expect(find.text('Body'), findsOneWidget);
    });

    testWidgets('adds and removes a header row', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: RestClientPage()));

      await tester.tap(find.textContaining('Headers'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Remove header'), findsOneWidget);

      await tester.tap(find.text('Add header'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Remove header'), findsNWidgets(2));

      await tester.tap(find.byTooltip('Remove header').first);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Remove header'), findsOneWidget);
    });

    testWidgets('reports a failing native request', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: RestClientPage()));

      // The Rust core is not initialized in a widget test: the failure is
      // reported in the response card instead of escaping the page.
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      expect(find.textContaining('The request failed'), findsOneWidget);
    });

    testWidgets('records history, restores a request, and clears history', (
      tester,
    ) async {
      final calls = <HttpRequestSpec>[];
      await tester.pumpWidget(
        MaterialApp(
          home: RestClientPage(
            executeRequest: (request) async {
              calls.add(request);
              return _fakeResponse(body: '{"url":"${request.url}"}');
            },
          ),
        ),
      );

      // Empty history state
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(find.text('No requests yet'), findsOneWidget);
      Navigator.pop(tester.element(find.text('No requests yet')));
      await tester.pumpAndSettle();

      // Send first GET request
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('200 OK'), findsOneWidget);
      expect(find.textContaining('42 ms'), findsOneWidget);

      // Switch to POST with a different URL and body
      await tester.tap(find.text('GET'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('POST').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'https://example.com/items',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '{"key": "value"}'),
        '{"name":"rust"}',
      );
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(calls, hasLength(2));
      expect(calls.last.method, HttpMethod.post);
      expect(calls.last.body, '{"name":"rust"}');

      // Open history and restore the earlier GET request
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(find.text('2 saved'), findsOneWidget);
      await tester.tap(find.text('https://api.github.com/zen'));
      await tester.pumpAndSettle();

      expect(find.text('GET'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        'https://api.github.com/zen',
      );

      // Clear history
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(find.text('No requests yet'), findsOneWidget);
    });

    testWidgets('switches response tabs and copies response body', (
      tester,
    ) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: RestClientPage(
            executeRequest: (_) async => _fakeResponse(
              body: '{"hello":"world"}',
              headers: const [HttpHeader(name: 'x-test', value: 'ok-header')],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      // Pretty-printed JSON body visible and copyable
      expect(find.textContaining('"hello": "world"'), findsOneWidget);
      await tester.tap(find.byTooltip('Copy body'));
      await tester.pumpAndSettle();
      expect(copiedText, contains('"hello": "world"'));
      expect(find.text('Response copied.'), findsOneWidget);

      // Switch to Response Headers tab
      await tester.tap(find.text('Headers (1)').last);
      await tester.pumpAndSettle();
      expect(find.text('x-test'), findsOneWidget);
      expect(find.text('ok-header'), findsOneWidget);
      resetToasts();
    });
  });
}
