import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/utils/json_converters.dart';

const String _digest =
    '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';

void main() {
  group('TolerantStringConverter', () {
    test('trims and rejects blanks and non-strings', () {
      expect(TolerantStringConverter.read('  value '), 'value');
      expect(TolerantStringConverter.read('   '), isNull);
      expect(TolerantStringConverter.read(42), isNull);
      expect(TolerantStringConverter.read(null), isNull);
    });
  });

  group('TolerantIntConverter', () {
    test('accepts ints, doubles and numeric strings', () {
      expect(TolerantIntConverter.read(3), 3);
      expect(TolerantIntConverter.read(3.9), 3);
      expect(TolerantIntConverter.read(' 42 '), 42);
    });

    test('rejects malformed values', () {
      expect(TolerantIntConverter.read('forty-two'), isNull);
      expect(TolerantIntConverter.read(null), isNull);
      expect(TolerantIntConverter.read(<int>[1]), isNull);
    });
  });

  group('TolerantDateTimeConverter', () {
    test('parses ISO-8601 and rejects anything else', () {
      expect(
        TolerantDateTimeConverter.read('2024-01-02T03:04:05Z'),
        DateTime.utc(2024, 1, 2, 3, 4, 5),
      );
      expect(TolerantDateTimeConverter.read('not a date'), isNull);
      expect(TolerantDateTimeConverter.read(12), isNull);
    });
  });

  group('StringListConverter', () {
    test('keeps the trimmed non-empty strings and is unmodifiable', () {
      final List<String> values = StringListConverter.read(<Object?>[
        ' a ',
        1,
        '',
        'b',
      ]);
      expect(values, <String>['a', 'b']);
      expect(() => values.add('c'), throwsUnsupportedError);
    });

    test('a missing or malformed list is empty', () {
      expect(StringListConverter.read(null), isEmpty);
      expect(StringListConverter.read('a'), isEmpty);
    });
  });

  group('Sha256DigestConverter', () {
    test('accepts a bare digest and strips the algorithm prefix', () {
      expect(Sha256DigestConverter.read(_digest), _digest);
      expect(Sha256DigestConverter.read('sha256:$_digest'), _digest);
      expect(Sha256DigestConverter.read('SHA256:$_digest'), _digest);
    });

    test('rejects a malformed digest', () {
      expect(Sha256DigestConverter.read('sha256:abc'), isNull);
      expect(Sha256DigestConverter.read('md5:$_digest'), isNull);
      expect(Sha256DigestConverter.read(null), isNull);
    });
  });

  group('int casts', () {
    test('NumToIntConverter keeps the num coercion', () {
      expect(NumToIntConverter.read(1.5), 1);
      expect(() => NumToIntConverter.read('x'), throwsA(isA<TypeError>()));
    });

    test('StrictIntConverter refuses a double', () {
      expect(StrictIntConverter.read(2), 2);
      expect(() => StrictIntConverter.read(2.5), throwsA(isA<TypeError>()));
    });
  });
}
