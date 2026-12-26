import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/foreground_service_bridge.dart';
import 'package:rustdroid/src/rust/frb_generated.dart';

class _FakeBackgroundRustApi implements RustLibApi {
  int stopAllCalls = 0;

  @override
  Future<int> crateApiBackgroundStopAllBackgroundWork() async {
    stopAllCalls++;
    return 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String startChannel =
      'dev.flutter.pigeon.rustdroid.ServiceApi.startSession';
  const String stopChannel =
      'dev.flutter.pigeon.rustdroid.ServiceApi.stopSession';
  const String stopEventChannel =
      'dev.flutter.pigeon.rustdroid.ServiceEventsApi.stopSessionsRequested';
  const StandardMessageCodec codec = StandardMessageCodec();

  late _FakeBackgroundRustApi fakeApi;
  late List<String> calls;

  setUp(() {
    calls = <String>[];
    fakeApi = _FakeBackgroundRustApi();
    RustLib.initMock(api: fakeApi);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(startChannel, (ByteData? message) async {
          calls.add('start');
          return codec.encodeMessage(<Object?>[null]);
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(stopChannel, (ByteData? message) async {
          calls.add('stop');
          return codec.encodeMessage(<Object?>[null]);
        });
    ForegroundServiceBridge.initialize();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(startChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(stopChannel, null);
  });

  test(
    'notification stop action stops background work and ignores old tokens',
    () async {
      final int oldToken = await ForegroundServiceBridge.begin(label: 'Build');
      expect(calls, <String>['start']);

      // Deliver the Pigeon event as Android does when the user taps Stop.
      ByteData? reply;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            stopEventChannel,
            codec.encodeMessage(<Object?>[]),
            (ByteData? data) {
              reply = data;
            },
          );
      // Let the async handler finish.
      await pumpEventQueue();

      expect(reply, isNotNull);
      expect(fakeApi.stopAllCalls, 1);
      expect(calls, <String>['start', 'stop']);

      // A new session starts after Stop; ending the old token must be a no-op.
      final int newToken = await ForegroundServiceBridge.begin(
        label: 'Terminal',
      );
      await ForegroundServiceBridge.end(oldToken);
      expect(calls, <String>['start', 'stop', 'start']);

      // Ending the current token stops the service normally.
      await ForegroundServiceBridge.end(newToken);
      expect(calls, <String>['start', 'stop', 'start', 'stop']);
    },
  );
}
