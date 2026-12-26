import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/seasonal_effects.dart';

void main() {
  group('SeasonalConfig', () {
    test('resolves all four seasons from calendar month', () {
      expect(
        SeasonalConfig.seasonForDate(DateTime(2026, 12, 26)),
        AppSeason.winter,
      );
      expect(
        SeasonalConfig.seasonForDate(DateTime(2026, 1, 10)),
        AppSeason.winter,
      );
      expect(
        SeasonalConfig.seasonForDate(DateTime(2026, 4, 10)),
        AppSeason.spring,
      );
      expect(
        SeasonalConfig.seasonForDate(DateTime(2026, 7, 10)),
        AppSeason.summer,
      );
      expect(
        SeasonalConfig.seasonForDate(DateTime(2026, 10, 10)),
        AppSeason.autumn,
      );
    });

    test('detects special calendar date easter eggs', () {
      expect(
        SeasonalConfig.specialDayForDate(DateTime(2026, 1, 1)),
        SpecialDay.newYear,
      );
      expect(
        SeasonalConfig.specialDayForDate(DateTime(2026, 4, 1)),
        SpecialDay.aprilFools,
      );
      expect(
        SeasonalConfig.specialDayForDate(DateTime(2026, 5, 15)),
        SpecialDay.rustBirthday,
      );
      expect(
        SeasonalConfig.specialDayForDate(DateTime(2026, 10, 31)),
        SpecialDay.halloween,
      );
      expect(
        SeasonalConfig.specialDayForDate(DateTime(2026, 12, 25)),
        SpecialDay.holidays,
      );
      expect(
        SeasonalConfig.specialDayForDate(DateTime(2026, 8, 12)),
        SpecialDay.none,
      );
    });

    test('resolves time-of-day greetings cleanly', () {
      expect(SeasonalConfig.timeGreetingForHour(8), 'Good morning,');
      expect(SeasonalConfig.timeGreetingForHour(14), 'Good afternoon,');
      expect(SeasonalConfig.timeGreetingForHour(19), 'Good evening,');
      expect(SeasonalConfig.timeGreetingForHour(23), 'Late-night coding,');
      expect(SeasonalConfig.timeGreetingForHour(2), 'Late-night coding,');
    });

    test('override disables effects when set to off', () {
      final config = SeasonalConfig.resolve(
        now: DateTime(2026, 12, 25, 14),
        override: SeasonalOverride.off,
      );
      expect(config.effectsEnabled, isFalse);
      expect(config.promptGlyph, isEmpty);
    });
  });
}
