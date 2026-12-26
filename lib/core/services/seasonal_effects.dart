import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Seasons supported by RustDroid's subtle ambient backdrop and easter eggs.
enum AppSeason { winter, spring, summer, autumn }

/// Calendar dates with subtle developer-themed easter eggs.
enum SpecialDay {
  none,
  newYear,
  aprilFools,
  rustBirthday,
  halloween,
  holidays,
}

/// Optional user-triggered preview override (activated via the Settings
/// version-badge tap easter egg). `null` means automatic calendar detection.
enum SeasonalOverride { winter, spring, summer, autumn, off }

/// Resolved seasonal configuration driving greetings, particle accents, and
/// secret tap messages across the app.
@immutable
class SeasonalConfig {
  const SeasonalConfig({
    required this.season,
    required this.specialDay,
    required this.effectsEnabled,
    required this.promptGlyph,
    required this.salutation,
    required this.tagline,
    required this.editorEmptyHint,
    required this.easterEggToast,
    required this.particleColor,
    required this.secondaryParticleColor,
  });

  final AppSeason season;
  final SpecialDay specialDay;
  final bool effectsEnabled;
  final String promptGlyph;
  final String salutation;
  final String tagline;
  final String editorEmptyHint;
  final String easterEggToast;
  final Color particleColor;
  final Color secondaryParticleColor;

  /// Resolves the greeting prefix for the hour of day (`0..23`).
  static String timeGreetingForHour(int hour) {
    if (hour >= 5 && hour < 12) return 'Good morning,';
    if (hour >= 12 && hour < 17) return 'Good afternoon,';
    if (hour >= 17 && hour < 22) return 'Good evening,';
    return 'Late-night coding,';
  }

  /// Resolves the season for a given calendar date (Northern Hemisphere default).
  static AppSeason seasonForDate(DateTime date) {
    return switch (date.month) {
      12 || 1 || 2 => AppSeason.winter,
      3 || 4 || 5 => AppSeason.spring,
      6 || 7 || 8 => AppSeason.summer,
      _ => AppSeason.autumn,
    };
  }

  /// Resolves any special calendar date easter egg.
  static SpecialDay specialDayForDate(DateTime date) {
    if (date.month == 1 && date.day == 1) return SpecialDay.newYear;
    if (date.month == 4 && date.day == 1) return SpecialDay.aprilFools;
    if (date.month == 5 && date.day == 15) return SpecialDay.rustBirthday;
    if (date.month == 10 && date.day == 31) return SpecialDay.halloween;
    if (date.month == 12 && date.day >= 24 && date.day <= 26) {
      return SpecialDay.holidays;
    }
    return SpecialDay.none;
  }

  /// Computes the active [SeasonalConfig] for [now] and an optional [override].
  static SeasonalConfig resolve({
    DateTime? now,
    SeasonalOverride? override,
  }) {
    final date = now ?? clock.now();
    final effectsEnabled = override != SeasonalOverride.off;
    final season = switch (override) {
      SeasonalOverride.winter => AppSeason.winter,
      SeasonalOverride.spring => AppSeason.spring,
      SeasonalOverride.summer => AppSeason.summer,
      SeasonalOverride.autumn => AppSeason.autumn,
      SeasonalOverride.off || null => seasonForDate(date),
    };
    final specialDay = override == null
        ? specialDayForDate(date)
        : SpecialDay.none;

    final isLateNight = date.hour >= 22 || date.hour < 5;

    final (glyph, pColor, sColor, eggToast) = switch (season) {
      AppSeason.winter => (
        '❄',
        const Color(0xFFE6F1FF),
        const Color(0xFFA8D1FF),
        'Ferris built a snowman in target/debug!',
      ),
      AppSeason.spring => (
        '❀',
        const Color(0xFFFFC8DD),
        const Color(0xFFFFAFCC),
        'Fresh crates are blooming!',
      ),
      AppSeason.summer => (
        '✦',
        const Color(0xFFFFE082),
        const Color(0xFF80DEEA),
        'Hot reloads, cool breezes.',
      ),
      AppSeason.autumn => (
        '❦',
        const Color(0xFFDEA584),
        const Color(0xFFE07A5F),
        'Zero-cost falling leaves!',
      ),
    };

    var salutation = isLateNight ? 'Night owl.' : 'Rustacean.';
    var tagline = switch (season) {
      AppSeason.winter => 'Stay cozy. Compile hot.',
      AppSeason.spring => 'New traits, clean builds.',
      AppSeason.summer => 'Fast binaries, zero sweat.',
      AppSeason.autumn => 'Crisp air, zero warnings.',
    };
    var emptyHint = switch (season) {
      AppSeason.winter => 'Hot tea and fast builds.',
      AppSeason.spring => 'Plant a new module.',
      AppSeason.summer => 'Light code, bright day.',
      AppSeason.autumn => 'Clean refs, crisp syntax.',
    };

    if (isLateNight && specialDay == SpecialDay.none) {
      tagline = 'The borrow checker never sleeps.';
    }

    switch (specialDay) {
      case SpecialDay.newYear:
        salutation = 'Rustacean.';
        tagline = 'Happy New Year — may your builds stay green.';
        emptyHint = 'Fresh year, fresh Cargo.lock.';
      case SpecialDay.aprilFools:
        tagline = 'Everything compiles first try (just kidding).';
        emptyHint = 'unsafe { /* trust me */ }';
      case SpecialDay.rustBirthday:
        salutation = 'Rustacean.';
        tagline = 'Happy Rust 1.0 birthday (May 15, 2015)!';
        emptyHint = 'Cheers to fearless concurrency.';
      case SpecialDay.halloween:
        salutation = 'Rustacean.';
        tagline = 'Beware dangling pointers tonight.';
        emptyHint = 'No undefined behavior here.';
      case SpecialDay.holidays:
        tagline = 'Cozy season. Ship something kind.';
        emptyHint = 'Warm snow, green tests.';
      case SpecialDay.none:
        break;
    }

    return SeasonalConfig(
      season: season,
      specialDay: specialDay,
      effectsEnabled: effectsEnabled,
      promptGlyph: effectsEnabled ? glyph : '',
      salutation: salutation,
      tagline: tagline,
      editorEmptyHint: emptyHint,
      easterEggToast: eggToast,
      particleColor: pColor,
      secondaryParticleColor: sColor,
    );
  }
}

/// Optional runtime override cycled by the Settings version easter egg.
class SeasonalOverrideNotifier extends Notifier<SeasonalOverride?> {
  @override
  SeasonalOverride? build() => null;

  /// Cycles: `null (auto) -> winter -> autumn -> spring -> summer -> off -> null`.
  SeasonalOverride? cycle() {
    const order = <SeasonalOverride?>[
      null,
      SeasonalOverride.winter,
      SeasonalOverride.autumn,
      SeasonalOverride.spring,
      SeasonalOverride.summer,
      SeasonalOverride.off,
    ];
    final nextIndex = (order.indexOf(state) + 1) % order.length;
    state = order[nextIndex];
    return state;
  }

  void setOverride(SeasonalOverride? value) => state = value;
}

final seasonalOverrideProvider =
    NotifierProvider<SeasonalOverrideNotifier, SeasonalOverride?>(
      SeasonalOverrideNotifier.new,
    );

/// Resolved active [SeasonalConfig] reacting to [seasonalOverrideProvider].
final seasonalConfigProvider = Provider<SeasonalConfig>((ref) {
  final override = ref.watch(seasonalOverrideProvider);
  return SeasonalConfig.resolve(override: override);
});
