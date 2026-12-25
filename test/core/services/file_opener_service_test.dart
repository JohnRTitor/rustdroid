import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/file_opener_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String channel = 'dev.flutter.pigeon.rustdroid.ShareApi.openWithSystemApp';
  const StandardMessageCodec codec = StandardMessageCodec();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel, null);
  });

  test('succeeds when the platform handler replies with null', () async {
    String? openedPath;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel, (ByteData? message) async {
          final List<Object?> args = codec.decodeMessage(message) as List<Object?>;
          openedPath = args.first as String?;
          return codec.encodeMessage(<Object?>[null]);
        });

    await FileOpenerService.openWithSystemApp('/projects/demo/doc.pdf');

    expect(openedPath, '/projects/demo/doc.pdf');
  });

  test('maps a Pigeon error reply to FileOpenerException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel, (ByteData? message) async {
          return codec.encodeMessage(<Object?>[
            'NO_APP',
            'No application can open this PDF.',
            null,
          ]);
        });

    await expectLater(
      FileOpenerService.openWithSystemApp('/projects/demo/doc.pdf'),
      throwsA(
        isA<FileOpenerException>().having(
          (e) => e.message,
          'message',
          'No application can open this PDF.',
        ),
      ),
    );
  });

  test('maps a missing platform handler to FileOpenerException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel, null);

    await expectLater(
      FileOpenerService.openWithSystemApp('/projects/demo/doc.pdf'),
      throwsA(
        isA<FileOpenerException>().having(
          (e) => e.message,
          'message',
          contains('Unable to establish connection on channel'),
        ),
      ),
    );
  });
}
