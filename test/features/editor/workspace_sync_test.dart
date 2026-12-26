import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/controllers/editor_controller.dart';
import 'package:rustdroid/src/rust/api/runtime.dart';
import 'package:rustdroid/src/rust/editor/workspace.dart';

void main() {
  group('EditorController workspace sync optimizations', () {
    test('cursor-only moves do not schedule or trigger saves', () async {
      final saves = <WorkspaceState>[];
      final container = ProviderContainer(
        overrides: [
          workspaceSaveFnProvider.overrideWithValue(({
            required String projectRoot,
            required WorkspaceState state,
          }) async {
            saves.add(state);
          }),
          workspaceLoadFnProvider.overrideWithValue(
            ({required String projectRoot}) async => null,
          ),
          workspaceClearFnProvider.overrideWithValue(
            ({required String projectRoot}) async {},
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(
        editorControllerProvider('/proj/cursor').notifier,
      );
      controller.onCursorMoved(5, 10);
      controller.onCursorMoved(6, 2);
      controller.onCursorMoved(7, 1);

      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(saves, isEmpty);

      // Explicit flush persists the latest cursor position once.
      await controller.saveWorkspace();
      expect(saves, hasLength(1));
      expect(saves.single.cursor.line, 7);
      expect(saves.single.cursor.column, 1);

      // Flushing again with identical state skips the save.
      await controller.saveWorkspace();
      expect(saves, hasLength(1));
    });

    test(
      'structural saves coalesce bursts and skip unchanged snapshots',
      () async {
        final saves = <WorkspaceState>[];
        final container = ProviderContainer(
          overrides: [
            workspaceSaveFnProvider.overrideWithValue(({
              required String projectRoot,
              required WorkspaceState state,
            }) async {
              saves.add(state);
            }),
            workspaceLoadFnProvider.overrideWithValue(
              ({required String projectRoot}) async => null,
            ),
            workspaceClearFnProvider.overrideWithValue(
              ({required String projectRoot}) async {},
            ),
          ],
        );
        addTearDown(container.dispose);

        final controller = container.read(
          editorControllerProvider('/proj/burst').notifier,
        );
        controller.setFolderExpanded('/proj/burst/src', true);
        controller.setFolderExpanded('/proj/burst/tests', true);
        controller.setFolderExpanded('/proj/burst/benches', true);

        // Explicit save cancels the pending debounce timer and writes once.
        await controller.saveWorkspace();
        expect(saves, hasLength(1));
        expect(saves.single.expandedFolders, <String>[
          '/proj/burst/benches',
          '/proj/burst/src',
          '/proj/burst/tests',
        ]);

        // Waiting past the debounce window must not fire a duplicate write.
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        expect(saves, hasLength(1));
      },
    );

    test('restoreWorkspace suppresses redundant re-saves', () async {
      final tmp = Directory.systemTemp.createTempSync('rustdroid_ws_restore_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final mainFile = File('${tmp.path}/main.rs')
        ..writeAsStringSync('fn main() {}');

      final saves = <WorkspaceState>[];
      final container = ProviderContainer(
        overrides: [
          workspaceSaveFnProvider.overrideWithValue(({
            required String projectRoot,
            required WorkspaceState state,
          }) async {
            saves.add(state);
          }),
          workspaceLoadFnProvider.overrideWithValue(
            ({required String projectRoot}) async => WorkspaceState(
              openedFiles: <String>[mainFile.path],
              activeFile: mainFile.path,
              cursor: const TextPosition(line: 1, column: 1),
              expandedFolders: <String>['${tmp.path}/b', '${tmp.path}/a'],
            ),
          ),
          workspaceClearFnProvider.overrideWithValue(
            ({required String projectRoot}) async {},
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(
        editorControllerProvider(tmp.path).notifier,
      );
      expect(await controller.restoreWorkspace(), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(saves, isEmpty);

      // Flushing an unchanged restored session is a no-op.
      await controller.saveWorkspace();
      expect(saves, isEmpty);
    });

    test('global workspaceResetEpoch bump suppresses immediate re-write on dispose', () async {
      final saves = <WorkspaceState>[];
      final container = ProviderContainer(
        overrides: [
          workspaceSaveFnProvider.overrideWithValue(({
            required String projectRoot,
            required WorkspaceState state,
          }) async {
            saves.add(state);
          }),
          workspaceLoadFnProvider.overrideWithValue(
            ({required String projectRoot}) async => null,
          ),
          workspaceClearFnProvider.overrideWithValue(
            ({required String projectRoot}) async {},
          ),
        ],
      );

      final controller = container.read(
        editorControllerProvider('/proj/epoch').notifier,
      );
      controller.setFolderExpanded('/proj/epoch/src', true);

      // Simulates "Clear All Workspace State" in Settings while editor is open.
      container.read(workspaceResetEpochProvider.notifier).bump();
      container.dispose();

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(saves, isEmpty);
    });
  });
}
