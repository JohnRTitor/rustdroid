import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/file_opener_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String openChannel =
      'dev.flutter.pigeon.rustdroid.ShareApi.openWithSystemApp';
  const String shareChannel = 'dev.flutter.pigeon.rustdroid.ShareApi.shareFile';
  const StandardMessageCodec codec = StandardMessageCodec();

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(openChannel, null);
    messenger.setMockMessageHandler(shareChannel, null);
  });

  test('succeeds when the platform handler replies with null', () async {
    String? openedPath;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(openChannel, (ByteData? message) async {
          final List<Object?> args =
              codec.decodeMessage(message) as List<Object?>;
          openedPath = args.first as String?;
          return codec.encodeMessage(<Object?>[null]);
        });

    await FileOpenerService.openWithSystemApp('/projects/demo/doc.pdf');

    expect(openedPath, '/projects/demo/doc.pdf');
  });

  test('maps a Pigeon error reply to FileOpenerException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(openChannel, (ByteData? message) async {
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
        .setMockMessageHandler(openChannel, null);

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

  test('shareFile forwards path and subject over Pigeon', () async {
    String? sharedPath;
    String? sharedSubject;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(shareChannel, (ByteData? message) async {
          final List<Object?> args =
              codec.decodeMessage(message) as List<Object?>;
          sharedPath = args[0] as String?;
          sharedSubject = args[1] as String?;
          return codec.encodeMessage(<Object?>[null]);
        });

    await FileOpenerService.shareFile('/exports/demo.zip', subject: 'demo');

    expect(sharedPath, '/exports/demo.zip');
    expect(sharedSubject, 'demo');
  });

  test('shareFile maps a Pigeon error reply to FileOpenerException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(shareChannel, (ByteData? message) async {
          return codec.encodeMessage(<Object?>[
            'file_missing',
            'The file does not exist.',
            null,
          ]);
        });

    await expectLater(
      FileOpenerService.shareFile('/exports/demo.zip', subject: 'demo'),
      throwsA(
        isA<FileOpenerException>().having(
          (e) => e.message,
          'message',
          'The file does not exist.',
        ),
      ),
    );
  });

  test('shareFile falls back to error code when message is empty', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(shareChannel, (ByteData? message) async {
          return codec.encodeMessage(<Object?>['share_failed', '   ', null]);
        });

    await expectLater(
      FileOpenerService.shareFile('/exports/demo.zip'),
      throwsA(
        isA<FileOpenerException>().having(
          (e) => e.message,
          'message',
          'share_failed',
        ),
      ),
    );
  });

  test(
    'shareFile maps a missing platform handler to FileOpenerException',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler(shareChannel, null);

      await expectLater(
        FileOpenerService.shareFile('/exports/demo.zip'),
        throwsA(
          isA<FileOpenerException>().having(
            (e) => e.message,
            'message',
            contains('Unable to establish connection on channel'),
          ),
        ),
      );
    },
  );
}
