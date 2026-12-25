import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_fonts.dart';

void main() {
  group('monoFamilyFor', () {
    test('maps the stored ids onto their Flutter family', () {
      expect(monoFamilyFor('monospace'), 'monospace');
      expect(monoFamilyFor('jetBrainsMono'), 'JetBrainsMono');
    });

    test('falls back to the bundled family for an unknown id', () {
      expect(monoFamilyFor('unknown'), kAppMonoFontFamily);
      expect(monoFamilyFor(''), kAppMonoFontFamily);
    });
  });
}
