import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:rustdroid/core/services/app_logger.dart';

void main() {
  group('app logging', () {
    setUpAll(() {
      initAppLogging(level: Level.ALL);
    });

    setUp(() {
      Logger.root.level = Level.ALL;
    });

    test('a scoped logger records under the rustdroid prefix', () {
      final Logger logger = appLogger('test.scope');
      expect(logger.fullName, 'rustdroid.test.scope');

      logger.info('a marker message');

      final LogRecord record = appLogSnapshot.last;
      expect(record.loggerName, 'rustdroid.test.scope');
      expect(record.message, 'a marker message');
      expect(formatAppLogs().lastIndexOf('a marker message'), isNonNegative);
    });

    test('records below the configured level are not recorded', () {
      Logger.root.level = Level.WARNING;
      final Logger logger = appLogger('test.level');
      logger.info('hidden message');
      logger.warning('visible message');

      final List<LogRecord> records = appLogSnapshot;
      expect(
        records.any((record) => record.message == 'hidden message'),
        isFalse,
      );
      expect(records.last.message, 'visible message');
      expect(records.last.level, Level.WARNING);
    });

    test('the diagnostic buffer is bounded', () {
      final Logger logger = appLogger('test.buffer');
      for (var index = 0; index < 600; index++) {
        logger.fine('record $index');
      }

      final List<LogRecord> records = appLogSnapshot;
      expect(records.length, lessThanOrEqualTo(500));
      // The newest records are kept, the oldest ones are dropped.
      expect(records.last.message, 'record 599');
    });
  });
}
