import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/features/editor/controllers/editor_controller.dart';
import 'package:rustdroid/features/settings/controllers/settings_providers.dart';
import 'package:rustdroid/src/rust/api/settings.dart' as model;

/// Simulates `TomlSettingsBackend`'s asynchronous write lock: `get()` still
/// returns the previous value until the pending write completes.
class _DelayedSettingsBackend implements SettingsBackend {
  _DelayedSettingsBackend(this._values);

  final Map<String, Object?> _values;
  final List<Completer<void>> pendingWrites = <Completer<void>>[];

  @override
  Object? get(String key) => _values[key];

  @override
  Future<void> set(String key, Object? value) {
    final completer = Completer<void>();
    pendingWrites.add(completer);
    return completer.future.then((_) {
      _values[key] = value;
    });
  }

  @override
  Future<void> clear() async => _values.clear();

  @override
  Future<void> reload() async {}

  @override
  List<model.CustomTheme> get customThemes => const <model.CustomTheme>[];

  @override
  Future<void> setCustomThemes(List<model.CustomTheme> themes) async {}

  void flushAll() {
    for (final c in pendingWrites) {
      if (!c.isCompleted) c.complete();
    }
    pendingWrites.clear();
  }
}

void main() {
  test(
    'editorSettingsProvider pushes new state immediately without stale revert',
    () async {
      final backend = _DelayedSettingsBackend(<String, Object?>{
        SettingsStore.hideDotfilesKey: true,
        SettingsStore.wordWrapKey: false,
        SettingsStore.indentGuidesKey: true,
        SettingsStore.autoCloseBracketsKey: true,
      });
      final store = SettingsStore(backend);
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      const projectRoot = '/tmp/rustdroid_sync_test';
      final editorCtrl = container.read(
        editorControllerProvider(projectRoot).notifier,
      );

      // Mirror EditorPage's fixed ref.listen: pass `next` directly.
      container.listen<EditorSettingsState>(
        editorSettingsProvider,
        (previous, next) => editorCtrl.applyEditorSettings(next),
        fireImmediately: true,
      );

      // Backend write has NOT completed yet, so store still returns `true`!
      container.read(editorSettingsProvider.notifier).setHideDotfiles(false);
      expect(store.hideDotfiles, isTrue);
      expect(
        container.read(editorControllerProvider(projectRoot)).hideDotfiles,
        isFalse,
      );

      container.read(editorSettingsProvider.notifier).setWordWrap(true);
      expect(store.wordWrap, isFalse);
      expect(
        container
            .read(editorControllerProvider(projectRoot))
            .features['lineWrap'],
        isTrue,
      );

      container.read(editorSettingsProvider.notifier).setIndentGuides(false);
      expect(
        container
            .read(editorControllerProvider(projectRoot))
            .features['indentLineStatus'],
        isFalse,
      );

      container
          .read(editorSettingsProvider.notifier)
          .setAutoCloseBrackets(false);
      expect(
        container
            .read(editorControllerProvider(projectRoot))
            .features['autoCloseBrackets'],
        isFalse,
      );

      backend.flushAll();
      await Future<void>.delayed(Duration.zero);
      expect(store.hideDotfiles, isFalse);
      expect(store.wordWrap, isTrue);
      expect(store.indentGuides, isFalse);
      expect(store.autoCloseBrackets, isFalse);
    },
  );
}
