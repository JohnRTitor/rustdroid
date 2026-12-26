import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/mascot/crab_aquarium_sheet.dart';
import '../../../core/mascot/crab_companion_controller.dart';
import '../../../core/mascot/crab_painter.dart';
import '../../../core/mascot/crab_state.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_paths_service.dart';
import '../../../core/services/seasonal_effects.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/search.dart';
import '../controllers/editor_controller.dart';
import '../dialogs/run_config_dialog.dart';
import '../models/diagnostic_item.dart';
import '../models/lsp_status.dart';
import '../utils/executable_stager.dart';
import '../widgets/code_forge_view.dart';
import '../widgets/diagnostics/diagnostic_hover_popover.dart';
import '../widgets/diagnostics/editor_status_footer.dart';
import '../widgets/navigation/document_outline_sheet.dart';
import '../widgets/navigation/editor_actions_sheet.dart';
import '../widgets/navigation/file_tree_drawer.dart';
import '../widgets/navigation/opened_tabs_bar.dart';
import '../widgets/navigation/references_sheet.dart';
import '../widgets/navigation/symbol_bar.dart';
import '../widgets/preview/diff_viewer_modal.dart';
import '../widgets/preview/markdown_preview_view.dart';
import '../widgets/search/command_palette_dialog.dart';
import '../widgets/search/go_to_line_dialog.dart';
import '../widgets/search/project_search_dialog.dart';
import '../widgets/search/quick_open_dialog.dart';
import '../../terminal/controllers/terminal_workspace_controller.dart';
import '../../terminal/pages/terminal_page.dart';
import '../../terminal/widgets/terminal_drawer.dart';
import '../../../src/rust/api/build.dart';
import '../../../src/rust/api/build.dart' as build_api;
import '../../../src/rust/api/editor.dart' as editor_api;
import '../../../src/rust/editor/run_config.dart';
import '../../build/controllers/build_controller.dart';
import '../../build/widgets/streaming_build_sheet.dart';
import '../../git/controllers/git_controller.dart';
import '../../git/dialogs/git_status_sheet.dart';
import '../../settings/controllers/settings_providers.dart';
import '../../settings/pages/layout_settings_page.dart';
import '../../toolchain/controllers/toolchain_controller.dart';
import '../../toolchain/dialogs/toolchain_dialog.dart';

final Logger _log = appLogger('editor.page');

/// Full-featured dual-engine Code Editor page (CodeForge + Markdown Preview).
class EditorPage extends ConsumerStatefulWidget {
  final String projectPath;
  final String projectName;

  /// Files to open after the workspace was restored, for example a file that
  /// was shared to the app from another application.
  final List<String> initialFiles;

  const EditorPage({
    super.key,
    required this.projectPath,
    required this.projectName,
    this.initialFiles = const <String>[],
  });

  @override
  ConsumerState<EditorPage> createState() => _EditorPageState();

  /// Build the list of command palette actions offered by the editor.
  ///
  /// The action list is exposed as a static API so the available commands can
  /// be inspected (and asserted in tests) without opening the palette.
  static List<CommandPaletteAction> buildCommandPaletteActions({
    required BuildContext context,
    required EditorController controller,
    required BuildController buildController,
    required String projectPath,
    required String projectName,
    SettingsStore? settingsStore,
    ToolchainState? toolchainState,
    ToolchainController? toolchainController,
  }) {
    // An unknown toolchain status (the probe did not answer yet) keeps the
    // actions enabled: only a confirmed missing tool disables them.
    final bool cargoReady = toolchainState?.cargoAvailable != false;
    final bool analyzerReady = toolchainState?.rustAnalyzerAvailable != false;
    final bool lspReady =
        analyzerReady && controller.lspStatus == LspStatus.ready;
    final bool activeIsRust = controller.activeTab?.isRust == true;
    final bool formatEnabled = lspReady && activeIsRust;
    final String? cargoReason = cargoReady
        ? null
        : 'cargo is not installed - open the Toolchain manager';
    final String? analyzerReason = analyzerReady
        ? null
        : 'rust-analyzer is not installed - open the Toolchain manager';
    final String? lspReason = !analyzerReady
        ? analyzerReason
        : (lspReady ? null : 'the language server is not running');
    final String? formatReason =
        lspReason ??
        (activeIsRust ? null : 'formatting is only available for Rust files');

    return [
      CommandPaletteAction(
        id: 'cargo_build',
        title: 'Build Debug',
        category: 'Cargo',
        icon: Icons.play_arrow_rounded,
        shortcut: 'F5',
        enabled: cargoReady,
        disabledReason: cargoReason,
        onDisabledTap: cargoReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runCargoCommand(
          context,
          controller: controller,
          buildController: buildController,
          toolchainController: toolchainController,
          projectPath: projectPath,
          command: BuildCommand.build,
          profile: BuildProfile.debug,
        ),
      ),
      CommandPaletteAction(
        id: 'run_project',
        title: 'Run Project',
        category: 'Cargo',
        icon: Icons.play_circle_fill_rounded,
        shortcut: 'Shift+F5',
        enabled: cargoReady,
        disabledReason: cargoReason,
        onDisabledTap: cargoReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runProject(
          context,
          controller: controller,
          buildController: buildController,
          toolchainController: toolchainController,
          projectPath: projectPath,
        ),
      ),
      CommandPaletteAction(
        id: 'run_config',
        title: 'Edit Run Configuration',
        category: 'Cargo',
        icon: Icons.tune_rounded,
        onExecute: () => openRunConfig(context, projectPath: projectPath),
      ),
      CommandPaletteAction(
        id: 'cargo_release',
        title: 'Build Release',
        category: 'Cargo',
        icon: Icons.rocket_launch_rounded,
        shortcut: 'Ctrl+F5',
        enabled: cargoReady,
        disabledReason: cargoReason,
        onDisabledTap: cargoReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runCargoCommand(
          context,
          controller: controller,
          buildController: buildController,
          toolchainController: toolchainController,
          projectPath: projectPath,
          command: BuildCommand.build,
          profile: BuildProfile.release,
        ),
      ),
      CommandPaletteAction(
        id: 'cargo_check',
        title: 'Check (Analyze errors without building)',
        category: 'Cargo',
        icon: Icons.fact_check_outlined,
        enabled: cargoReady,
        disabledReason: cargoReason,
        onDisabledTap: cargoReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runCargoCommand(
          context,
          controller: controller,
          buildController: buildController,
          toolchainController: toolchainController,
          projectPath: projectPath,
          command: BuildCommand.check,
        ),
      ),
      CommandPaletteAction(
        id: 'cargo_test',
        title: 'Run Unit Tests',
        category: 'Cargo',
        icon: Icons.quiz_outlined,
        enabled: cargoReady,
        disabledReason: cargoReason,
        onDisabledTap: cargoReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runCargoCommand(
          context,
          controller: controller,
          buildController: buildController,
          toolchainController: toolchainController,
          projectPath: projectPath,
          command: BuildCommand.test,
        ),
      ),
      CommandPaletteAction(
        id: 'cargo_clean',
        title: 'Clean Target Directory',
        category: 'Cargo',
        icon: Icons.cleaning_services_rounded,
        enabled: cargoReady,
        disabledReason: cargoReason,
        onDisabledTap: cargoReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runCargoCommand(
          context,
          controller: controller,
          buildController: buildController,
          toolchainController: toolchainController,
          projectPath: projectPath,
          command: BuildCommand.clean,
        ),
      ),
      CommandPaletteAction(
        id: 'git_status',
        title: 'View Git Status & Commits',
        category: 'Git',
        icon: Icons.fork_right_rounded,
        onExecute: () => GitStatusSheet.show(
          context: context,
          repoPath: projectPath,
          projectName: projectName,
        ),
      ),
      CommandPaletteAction(
        id: 'git_workspace',
        title: 'Open Full Git Workspace',
        category: 'Git',
        icon: Icons.open_in_full_rounded,
        onExecute: () => GitRoute(
          projectPath: projectPath,
          projectName: projectName,
        ).push(context),
      ),
      CommandPaletteAction(
        id: 'diff_unsaved',
        title: 'View Unsaved Changes',
        category: 'Git',
        icon: Icons.difference_outlined,
        enabled: controller.activeTab?.isDirty == true,
        disabledReason: controller.activeTab == null
            ? 'no file is open'
            : 'the active file has no unsaved changes',
        onExecute: () {
          final tab = controller.activeTab;
          if (tab == null || !tab.isDirty) return;
          DiffViewerModal.show(
            context: context,
            oldText: tab.originalContent,
            newText: tab.content,
            filename: tab.filename,
            themeName: controller.currentTheme,
            fontSize: controller.fontSize,
          );
        },
      ),
      CommandPaletteAction(
        id: 'reset_workspace',
        title: 'Reset Editor Session',
        category: 'Editor',
        icon: Icons.layers_clear_outlined,
        onExecute: () async {
          final hasDirty = controller.openTabs.any((t) => t.isDirty);
          if (hasDirty) {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Reset editor session?'),
                content: const Text(
                  'Open tabs (including unsaved edits) and expanded folders '
                  'will be closed and the saved workspace cleared.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Reset'),
                  ),
                ],
              ),
            );
            if (confirmed != true) return;
          }
          await controller.resetWorkspace();
        },
      ),
      CommandPaletteAction(
        id: 'format_code',
        title: 'Format Document (rustfmt)',
        category: 'Editor',
        icon: Icons.format_align_left_rounded,
        shortcut: 'Shift+Alt+F',
        enabled: formatEnabled,
        disabledReason: formatReason,
        onDisabledTap: analyzerReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => formatDocument(context, controller: controller),
      ),
      CommandPaletteAction(
        id: 'lsp_definition',
        title: 'Go to Definition',
        category: 'LSP',
        icon: Icons.my_location_rounded,
        shortcut: 'F12',
        enabled: formatEnabled,
        disabledReason: formatReason,
        onExecute: () => goToDefinition(context, controller: controller),
      ),
      CommandPaletteAction(
        id: 'lsp_references',
        title: 'Find All References',
        category: 'LSP',
        icon: Icons.link_rounded,
        shortcut: 'Shift+F12',
        enabled: formatEnabled,
        disabledReason: formatReason,
        onExecute: () => findReferences(context, controller: controller),
      ),
      CommandPaletteAction(
        id: 'lsp_rename',
        title: 'Rename Symbol',
        category: 'LSP',
        icon: Icons.drive_file_rename_outline_rounded,
        shortcut: 'F2',
        enabled: formatEnabled,
        disabledReason: formatReason,
        onExecute: () => renameSymbol(context, controller: controller),
      ),
      CommandPaletteAction(
        id: 'lsp_quick_fix',
        title: 'Quick Fix & Hover Info',
        category: 'LSP',
        icon: Icons.lightbulb_outline_rounded,
        shortcut: 'Ctrl+.',
        enabled: formatEnabled,
        disabledReason: formatReason,
        onExecute: () => showQuickFixAndHover(context, controller: controller),
      ),
      CommandPaletteAction(
        id: 'lsp_outline',
        title: 'Document Outline',
        category: 'LSP',
        icon: Icons.account_tree_outlined,
        shortcut: 'Ctrl+Shift+O',
        enabled: formatEnabled,
        disabledReason: formatReason,
        onExecute: () => showOutline(context, controller: controller),
      ),
      CommandPaletteAction(
        id: 'lsp_flycheck',
        title: 'Run rust-analyzer Check (Flycheck)',
        category: 'LSP',
        icon: Icons.radar_rounded,
        enabled: lspReady,
        disabledReason: lspReason,
        onExecute: () => controller.runFlycheck(),
      ),
      CommandPaletteAction(
        id: 'search_replace',
        title: 'Find and Replace',
        category: 'Editor',
        icon: Icons.search_rounded,
        shortcut: 'Ctrl+F',
        onExecute: () => controller.openSearch(),
      ),
      CommandPaletteAction(
        id: 'save_all',
        title: 'Save All Files',
        category: 'Editor',
        icon: Icons.save_rounded,
        shortcut: 'Ctrl+Shift+S',
        onExecute: () => controller.saveAllFiles(),
      ),
      CommandPaletteAction(
        id: 'quick_open',
        title: 'Quick Open File',
        category: 'Editor',
        icon: Icons.search_rounded,
        shortcut: 'Ctrl+P',
        onExecute: () async {
          final path = await QuickOpenDialog.show(
            context,
            projectRoot: projectPath,
            hideDotfiles: settingsStore?.hideDotfiles ?? true,
          );
          if (path != null) await controller.openFile(path);
        },
      ),
      CommandPaletteAction(
        id: 'search_project',
        title: 'Search in Project',
        category: 'Editor',
        icon: Icons.manage_search_rounded,
        shortcut: 'Ctrl+Shift+F',
        onExecute: () => openProjectSearch(
          context,
          controller: controller,
          projectPath: projectPath,
        ),
      ),
      CommandPaletteAction(
        id: 'go_to_line',
        title: 'Go to Line',
        category: 'Editor',
        icon: Icons.format_list_numbered_rounded,
        shortcut: 'Ctrl+G',
        onExecute: () async {
          final tab = controller.activeTab;
          if (tab == null) return;
          final maxLine = tab.content.split('\n').length;
          final line = await GoToLineDialog.show(context, maxLine: maxLine);
          if (line != null) controller.goToLine(line);
        },
      ),
      CommandPaletteAction(
        id: 'switch_theme',
        title: 'Switch Color Theme',
        category: 'Appearance',
        icon: Icons.palette_outlined,
        onExecute: () => showThemeSelector(context, controller),
      ),
      CommandPaletteAction(
        id: 'layout_sizing',
        title: 'Layout & Sizing Settings',
        category: 'Appearance',
        icon: Icons.view_quilt_outlined,
        onExecute: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const LayoutSettingsPage()),
        ),
      ),
      CommandPaletteAction(
        id: 'inspect_toolchain',
        title: 'Inspect Rust Toolchain Versions',
        category: 'Toolchain',
        icon: Icons.build_circle_outlined,
        onExecute: () =>
            ToolchainDialog.show(context, settingsStore: settingsStore),
      ),
      CommandPaletteAction(
        id: 'lsp_restart',
        title: 'Restart Language Server',
        category: 'Editor',
        icon: Icons.restart_alt_rounded,
        shortcut: 'Ctrl+Shift+R',
        enabled: !controller.isRestartingLsp && analyzerReady,
        disabledReason: controller.isRestartingLsp
            ? 'the language server is restarting'
            : analyzerReason,
        onDisabledTap: analyzerReady
            ? null
            : () => const ToolchainRoute().push(context),
        onExecute: () => runLspCommand(
          context,
          controller: controller,
          restart: true,
          toolchainController: toolchainController,
        ),
      ),
      CommandPaletteAction(
        id: 'lsp_stop',
        title: 'Stop Language Server',
        category: 'Editor',
        icon: Icons.stop_circle_outlined,
        enabled:
            !controller.isRestartingLsp &&
            analyzerReady &&
            controller.lspStatus != LspStatus.stopped,
        disabledReason: !analyzerReady
            ? analyzerReason
            : (controller.lspStatus == LspStatus.stopped
                  ? 'the language server is not running'
                  : 'the language server is restarting'),
        onExecute: () => runLspCommand(
          context,
          controller: controller,
          restart: false,
          toolchainController: toolchainController,
        ),
      ),
      CommandPaletteAction(
        id: 'open_terminal',
        title: 'Open Interactive PTY Terminal',
        category: 'Terminal',
        icon: Icons.terminal_rounded,
        onExecute: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => TerminalPage(
                cwd: projectPath,
                title: '$projectName Terminal',
              ),
            ),
          );
        },
      ),
    ];
  }

  /// Runs a Cargo command and surfaces its output to the user.
  static Future<void> runCargoCommand(
    BuildContext context, {
    required EditorController controller,
    required BuildController buildController,
    required String projectPath,
    required BuildCommand command,
    BuildProfile? profile,
    ToolchainController? toolchainController,
  }) async {
    // The palette is built once: the availability captured when it opened can
    // be stale by the time an entry is tapped, so it is re-checked here.
    if (!_ensureToolAvailable(
      context,
      available: toolchainController?.cargoAvailable,
      tool: 'cargo',
    )) {
      return;
    }
    await controller.saveAllFiles();
    if (!context.mounted) return;

    final cmdName = profile != null
        ? 'cargo ${command.name} --${profile.name}'
        : 'cargo ${command.name}';
    final BuildResult? result = await StreamingBuildSheet.show(
      context,
      events: buildController.streamCargo(
        projectPath: projectPath,
        command: command,
        profileOverride: profile,
      ),
      commandName: cmdName,
      onSelectMessage: (msg) {
        if (msg.filePath != null && msg.filePath!.isNotEmpty) {
          controller.openDiagnostic(
            DiagnosticItem(
              fromLine: msg.range.start.line,
              toLine: msg.range.end.line,
              fromCol: msg.range.start.column,
              toCol: msg.range.end.column,
              severity: 'error',
              message: msg.message,
              filePath: msg.filePath,
            ),
          );
        } else {
          controller.goToLine(msg.range.start.line);
        }
      },
      onInstallToolchain: () => const ToolchainRoute().push(context),
    );
    if (result == null) return;

    // Always replace compiler diagnostics after build/check/test so a clean
    // rebuild clears stale errors from an earlier failed run.
    if (command != BuildCommand.clean) {
      final diags = buildController.toEditorDiagnostics(result.messages);
      controller.setDiagnostics(diags);
    }
  }

  /// Builds the project and launches the result.
  ///
  /// The build output is shown first: a failed build stays on the sheet with
  /// clickable diagnostics. A successful CLI build opens a terminal tab that
  /// runs the binary with the saved run configuration
  /// Loads the project run configuration from the central `project_state.redb`
  /// store.
  static Future<void> runProject(
    BuildContext context, {
    required EditorController controller,
    required BuildController buildController,
    required String projectPath,
    ToolchainController? toolchainController,
  }) async {
    if (!_ensureToolAvailable(
      context,
      available: toolchainController?.cargoAvailable,
      tool: 'cargo',
    )) {
      return;
    }
    final RunConfig runConfig;
    final CargoProject project;
    try {
      runConfig = await editor_api.loadRunConfig(projectRoot: projectPath);
      project = await build_api.inspectCargoProject(
        manifestPath: '$projectPath/Cargo.toml',
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('The run configuration could not be read: $error'),
          ),
        );
      }
      return;
    }

    // The run configuration decides whether the dirty files are saved first.
    if (runConfig.autoSaveBeforeRun) await controller.saveAllFiles();
    if (!context.mounted) return;

    final BuildProfile profile = runConfig.profile;
    final BuildResult? result = await StreamingBuildSheet.show(
      context,
      events: buildController.streamCargo(
        projectPath: projectPath,
        command: BuildCommand.build,
        profileOverride: profile,
        // The features and the target of the run configuration are part of
        // the build; the profile is passed separately as --release.
        extraArgs: editor_api.runConfigCargoArgs(
          config: runConfig,
          includeProfile: false,
        ),
      ),
      commandName: 'cargo build',
      onSelectMessage: (msg) {
        if (msg.filePath != null && msg.filePath!.isNotEmpty) {
          controller.openDiagnostic(
            DiagnosticItem(
              fromLine: msg.range.start.line,
              toLine: msg.range.end.line,
              fromCol: msg.range.start.column,
              toCol: msg.range.end.column,
              severity: 'error',
              message: msg.message,
              filePath: msg.filePath,
            ),
          );
        } else {
          controller.goToLine(msg.range.start.line);
        }
      },
      closeOnSuccess: true,
      onInstallToolchain: () => const ToolchainRoute().push(context),
    );
    if (result == null) return;

    // Always replace compiler diagnostics so a clean build clears stale errors.
    final diags = buildController.toEditorDiagnostics(result.messages);
    controller.setDiagnostics(diags);
    if (!context.mounted) return;

    if (!result.outcome.success) {
      // A failed build stays on the output sheet.
      return;
    }

    final CargoTarget? binary = _selectRunTarget(project, runConfig);
    if (binary == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No runnable binary target was found in Cargo.toml.'),
        ),
      );
      return;
    }
    final bool launchesGame = switch (runConfig.launchMode) {
      LaunchMode.auto => project.isNativeGame,
      LaunchMode.game => true,
      LaunchMode.terminal => false,
    };
    if (project.isNativeGame && launchesGame) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The native game host is not available on this build.'),
        ),
      );
      return;
    }

    final String directory = profile == BuildProfile.release
        ? 'release'
        : 'debug';
    final String targetRoot =
        build_api.cargoTargetDir(projectPath: projectPath) ??
        '$projectPath/target';
    final String executable = binary.kind == CargoTargetKind.example
        ? '$targetRoot/$directory/examples/${binary.name}'
        : '$targetRoot/$directory/${binary.name}';
    String launchPath = executable;
    final AppPaths? appPaths = AppPathsService.currentOrNull;
    if (appPaths != null &&
        needsExecutableStaging(
          executable,
          privateRoots: <String>[
            appPaths.filesDir.path,
            appPaths.supportDir.path,
            appPaths.cacheDir.path,
            appPaths.tmpDir.path,
          ],
          isAndroid: Platform.isAndroid,
        )) {
      try {
        launchPath = await stageExecutable(
          sourcePath: executable,
          cacheDir: appPaths.cacheDir,
        );
      } catch (error) {
        _log.warning('Failed to stage executable $executable: $error');
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not prepare binary to run: $error')),
        );
        return;
      }
      if (!context.mounted) return;
    }
    // The PTY runs the command through the shell: every argument is quoted so
    // a path or an argument with a space stays one argument.
    final String command = buildRunCommandArgs(
      launchPath,
      runConfig.args,
      isAndroid: Platform.isAndroid,
    ).map(quoteShellArgument).join(' ');
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TerminalPage(
          cwd: projectPath,
          title: 'Run ${binary.name}',
          initialCommand: command,
          initialEnv: <String, String>{
            for (final RunEnvVar entry in runConfig.env)
              entry.name: entry.value,
          },
        ),
      ),
    );
  }

  /// Quotes [value] for a POSIX shell.
  ///
  /// A plain argument stays readable; everything else is single quoted, with
  /// the embedded quotes escaped the POSIX way.
  static String quoteShellArgument(String value) {
    if (value.isEmpty) return "''";
    if (RegExp(r'^[A-Za-z0-9_./:=@%+,^-]+$').hasMatch(value)) return value;
    return "'${value.replaceAll("'", "'\\''")}'";
  }

  /// The target that is run: the configured one or the first binary.
  static CargoTarget? _selectRunTarget(
    CargoProject? project,
    RunConfig config,
  ) {
    if (project == null) return null;
    final RunTarget? target = config.target;
    if (target == null) {
      for (final CargoTarget candidate in project.targets) {
        if (candidate.kind == CargoTargetKind.bin) return candidate;
      }
      return null;
    }

    final CargoTargetKind kind = target.kind;
    // Only a binary or an example can be launched: a library, a test or a
    // benchmark has no executable to run.
    if (kind != CargoTargetKind.bin && kind != CargoTargetKind.example) {
      return null;
    }
    for (final CargoTarget candidate in project.targets) {
      if (candidate.name == target.name && candidate.kind == kind) {
        return candidate;
      }
    }
    return null;
  }

  /// Opens the editor of the run configuration of [projectPath].
  static Future<void> openRunConfig(
    BuildContext context, {
    required String projectPath,
  }) async {
    final bool? saved = await RunConfigDialog.show(context, projectPath);
    if (!context.mounted || saved == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? 'The run configuration was saved.'
              : 'The run configuration was reset.',
        ),
      ),
    );
  }

  /// Opens the project-wide search and jumps to the selected match.
  static Future<void> openProjectSearch(
    BuildContext context, {
    required EditorController controller,
    required String projectPath,
  }) async {
    final ProjectSearchSelection? selection = await ProjectSearchDialog.show(
      context,
      projectRoot: projectPath,
    );
    if (selection == null) return;
    await controller.openFile(selection.path);
    controller.goToLine(selection.line);
  }

  /// Run a language server command and report the outcome to the user.
  static Future<void> runLspCommand(
    BuildContext context, {
    required EditorController controller,
    required bool restart,
    ToolchainController? toolchainController,
  }) async {
    if (restart &&
        !_ensureToolAvailable(
          context,
          available: toolchainController?.rustAnalyzerAvailable,
          tool: 'rust-analyzer',
        )) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final success = restart
        ? await controller.restartLspServer()
        : await controller.stopLspServer();

    if (!context.mounted) return;

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          success
              ? (restart
                    ? 'Language server restarted.'
                    : 'Language server stopped.')
              : (controller.lspErrorMessage ??
                    (restart
                        ? 'Failed to restart the language server.'
                        : 'Failed to stop the language server.')),
        ),
      ),
    );
  }

  /// Formats the active document and reports the outcome.
  static Future<void> formatDocument(
    BuildContext context, {
    required EditorController controller,
  }) async {
    final success = await controller.formatDocument();
    if (!context.mounted) return;
    if (success) {
      if (controller.lastFormatUnchanged) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Document is already formatted.')),
        );
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          controller.lastFormatError ?? 'The document could not be formatted.',
        ),
      ),
    );
  }

  static Future<void> goToDefinition(
    BuildContext context, {
    required EditorController controller,
  }) async {
    final locs = await controller.fetchDefinitions(
      controller.cursorLine,
      controller.cursorCol,
    );
    if (!context.mounted) return;
    if (locs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No definition found.')));
      return;
    }
    if (locs.length == 1) {
      await controller.openLocation(locs.first);
    } else {
      await ReferencesSheet.show(
        context,
        title: 'Definitions',
        locations: locs,
        onSelectLocation: controller.openLocation,
      );
    }
  }

  static Future<void> findReferences(
    BuildContext context, {
    required EditorController controller,
  }) async {
    final locs = await controller.fetchReferences(
      controller.cursorLine,
      controller.cursorCol,
    );
    if (!context.mounted) return;
    await ReferencesSheet.show(
      context,
      title: 'References',
      locations: locs,
      onSelectLocation: controller.openLocation,
    );
  }

  static Future<void> renameSymbol(
    BuildContext context, {
    required EditorController controller,
  }) async {
    final textCtrl = TextEditingController();
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Symbol'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New name',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (newName == null || newName.trim().isEmpty || !context.mounted) return;
    final ok = await controller.renameSymbol(
      controller.cursorLine,
      controller.cursorCol,
      newName,
    );
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not rename symbol.')));
    }
  }

  static Future<void> showQuickFixAndHover(
    BuildContext context, {
    required EditorController controller,
  }) async {
    final line = controller.cursorLine;
    final col = controller.cursorCol;
    final diags = controller.diagnosticsAtPosition(line, col);
    final results = await Future.wait<Object?>([
      controller.fetchHover(line, col),
      controller.fetchCodeActions(diags, line, col),
    ]);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DiagnosticHoverPopover(
            diagnostics: diags,
            hoverInfo: results[0] as dynamic,
            codeActions: results[1] as dynamic,
            onDismiss: () => Navigator.pop(ctx),
            onApplyCodeAction: (action) async {
              Navigator.pop(ctx);
              await controller.applyCodeAction(action);
            },
            onGoToDefinition: () {
              Navigator.pop(ctx);
              goToDefinition(context, controller: controller);
            },
            onFindReferences: () {
              Navigator.pop(ctx);
              findReferences(context, controller: controller);
            },
            onRenameSymbol: () {
              Navigator.pop(ctx);
              renameSymbol(context, controller: controller);
            },
          ),
        ),
      ),
    );
  }

  static Future<void> showOutline(
    BuildContext context, {
    required EditorController controller,
  }) async {
    final symbols = await controller.fetchDocumentSymbols();
    if (!context.mounted) return;
    await DocumentOutlineSheet.show(
      context,
      symbols: symbols,
      onSelectSymbol: (sym) {
        controller.goToLine(
          sym.selectionRange.start.line,
          column: sym.selectionRange.start.column,
        );
      },
    );
  }

  /// Whether [tool] can run right now, telling the user when it cannot.
  ///
  /// `null` (not probed yet, or no controller in a unit test) counts as
  /// available.
  static bool _ensureToolAvailable(
    BuildContext context, {
    required bool? available,
    required String tool,
  }) {
    if (available != false) return true;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$tool is not installed.'),
          action: SnackBarAction(
            label: 'Install',
            onPressed: () => const ToolchainRoute().push(context),
          ),
        ),
      );
    return false;
  }

  /// Show the editor theme picker.
  static void showThemeSelector(
    BuildContext context,
    EditorController controller, {
    ValueChanged<String>? onThemeSelected,
  }) {
    AppThemeSwatchSheet.show(
      context,
      selectedThemeId: controller.currentTheme,
    ).then((selectedId) {
      if (selectedId == null) return;
      if (onThemeSelected != null) {
        onThemeSelected(selectedId);
      } else {
        controller.setTheme(selectedId);
      }
    });
  }
}

class _EditorPageState extends ConsumerState<EditorPage>
    with WidgetsBindingObserver {
  EditorController get _controller =>
      ref.read(editorControllerProvider(widget.projectPath).notifier);
  BuildController get _buildController =>
      ref.read(buildControllerProvider.notifier);
  GitController get _gitController => ref.read(gitControllerProvider.notifier);
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// The container of the page, captured before [dispose] because `ref` must
  /// not be used there.
  ProviderContainer? _container;

  /// The stream of the native file watcher of the project.
  StreamSubscription<FsEvent>? _fsSubscription;

  /// The id of the native watch, registered synchronously.
  int? _watchId;

  /// Whether a refresh triggered by the watcher is running.
  bool _refreshingFromWatcher = false;

  /// The last language server error the user dismissed.
  ///
  /// The banner is not shown again for the same message, but a new failure
  /// (a restart that failed differently) is reported.
  String? _dismissedLspError;

  /// Quiet idle timer that lets the crab take a coffee break after resting.
  Timer? _idleCoffeeTimer;

  void _resetIdleCoffeeTimer() {
    _idleCoffeeTimer?.cancel();
    _idleCoffeeTimer = Timer(const Duration(minutes: 2), () {
      if (!mounted) return;
      ref.read(crabCompanionControllerProvider.notifier).enterCoffeeBreak();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resetIdleCoffeeTimer();
    // The controller is a provider: its state must not be modified while the
    // page builds, so the workspace restore and the language server start
    // after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The editor actions are gated on the toolchain status: the first
      // caller probes it, every later one reuses the cached answer.
      ref.read(toolchainControllerProvider.notifier).loadToolchainInfo();
      _controller.initLsp();
      _initWorkspace();
    });
    _watchProject();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  /// Watches the project with the native watcher.
  ///
  /// The watcher belongs to the page, not to the drawer: it must survive the
  /// closing of the drawer and it is stopped exactly once, when the project
  /// is left. External changes refresh the file tree and the Git status.
  void _watchProject() {
    try {
      // The id is registered before the watch starts: a stop that arrives
      // before the asynchronous call starts is not lost.
      final int id = startProjectWatch();
      _watchId = id;
      _fsSubscription = watchProject(id: id, root: widget.projectPath).listen(
        _onFsEvent,
        onError: (Object error) {
          _log.warning('The file watcher reported an error: $error');
        },
      );
    } catch (error) {
      // Without the native core (unit tests) there is nothing to watch.
      _log.warning('Could not watch the project: $error');
    }
  }

  /// Refreshes the tree and the Git status after a change.
  ///
  /// The events of a burst can overlap: only one refresh runs at a time, the
  /// next event of the burst is covered by it.
  Future<void> _onFsEvent(FsEvent event) async {
    if (!mounted || _refreshingFromWatcher) return;
    _refreshingFromWatcher = true;
    try {
      // A worktree or a submodule has a `.git` *file* instead of a directory.
      final bool isGitRepository =
          FileSystemEntity.typeSync('${widget.projectPath}/.git') !=
          FileSystemEntityType.notFound;
      if (isGitRepository) {
        // The status is refreshed first: the tree rebuilds with the new
        // badges when it is reloaded.
        await _gitController.refreshStatus(widget.projectPath);
        if (!mounted) return;
      }
      await _controller.loadFileTree();
    } catch (error) {
      _log.warning('Could not refresh after a file change: $error');
    } finally {
      _refreshingFromWatcher = false;
    }
  }

  Future<void> _initWorkspace() async {
    try {
      _controller.applyEditorSettings(ref.read(editorSettingsProvider));
    } catch (_) {}
    try {
      final appearance = ref.read(appearanceSettingsProvider);
      _controller.applyAppearanceSettings(
        themeId: appearance.themeId,
        fontSize: appearance.editorFontSize,
        fontFamily: appearance.fontFamily,
      );
    } catch (_) {}
    try {
      final ra = ref.read(rustAnalyzerSettingsProvider);
      _controller.applyRustAnalyzerFeatures(
        inlayHints: ra.inlayHintsEnable,
        semanticTokens: ra.semanticTokensEnable,
      );
    } catch (_) {}
    await _controller.loadFileTree();
    // Reopen the previous session (tabs, active file, cursor) when there is one.
    if (!await _controller.restoreWorkspace()) {
      // Auto open main.rs or lib.rs or Cargo.toml if exists
      final candidates = [
        '${widget.projectPath}/src/main.rs',
        '${widget.projectPath}/src/lib.rs',
        '${widget.projectPath}/Cargo.toml',
      ];
      for (final candidate in candidates) {
        try {
          await _controller.openFile(candidate);
          if (_controller.openTabs.isNotEmpty) break;
        } catch (_) {}
      }
    }
    // Files shared to the app are opened last and the first one is focused.
    for (final String file in widget.initialFiles) {
      await _controller.openFile(file);
    }
    if (widget.initialFiles.isNotEmpty) {
      final int index = _controller.openTabs.indexWhere(
        (tab) => tab.path == widget.initialFiles.first,
      );
      if (index != -1) _controller.switchTab(index);
    }
  }

  Future<void> _runCargoCommand(
    BuildCommand cmd, [
    BuildProfile? profile,
  ]) async {
    // The entry points are disabled when the tool is known to be missing,
    // but a shortcut or a stale menu must not start a doomed build either.
    if (ref.read(toolchainControllerProvider).cargoAvailable == false) {
      _reportMissingTool('cargo');
      return;
    }
    await EditorPage.runCargoCommand(
      context,
      controller: _controller,
      buildController: _buildController,
      projectPath: widget.projectPath,
      command: cmd,
      profile: profile,
    );
  }

  /// Builds the project and launches the binary.
  Future<void> _runProject() async {
    if (ref.read(toolchainControllerProvider).cargoAvailable == false) {
      _reportMissingTool('cargo');
      return;
    }
    await EditorPage.runProject(
      context,
      controller: _controller,
      buildController: _buildController,
      projectPath: widget.projectPath,
    );
  }

  /// Run a language server command and report the outcome to the user.
  Future<void> _runLspCommand({required bool restart}) async {
    if (ref.read(toolchainControllerProvider).rustAnalyzerAvailable == false) {
      _reportMissingTool('rust-analyzer');
      return;
    }
    await EditorPage.runLspCommand(
      context,
      controller: _controller,
      restart: restart,
    );
  }

  /// Formats the active document, explaining when it cannot run.
  Future<void> _formatDocument() async {
    if (ref.read(toolchainControllerProvider).rustAnalyzerAvailable == false) {
      _reportMissingTool('rust-analyzer');
      return;
    }
    await EditorPage.formatDocument(context, controller: _controller);
  }

  Future<void> _saveCurrentFile() async {
    final saved = await _controller.saveCurrentFile();
    if (saved) {
      HapticFeedback.selectionClick();
      ref.read(crabCompanionControllerProvider.notifier).triggerSavedFlash();
    } else if (mounted && _controller.activeTab != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Failed to save the file.')));
    }
  }

  Future<void> _saveAllFiles() async {
    final saved = await _controller.saveAllFiles();
    if (saved) {
      HapticFeedback.selectionClick();
      ref.read(crabCompanionControllerProvider.notifier).triggerSavedFlash();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('One or more files could not be saved.')),
      );
    }
  }

  /// Tells the user that [tool] is missing and offers to install it.
  ///
  /// A disabled button is a dead end on a touch screen (the tooltip needs a
  /// long press), so the actions that can still be reached explain
  /// themselves and lead to the toolchain manager.
  void _reportMissingTool(String tool) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$tool is not installed.'),
          action: SnackBarAction(
            label: 'Install',
            onPressed: () => const ToolchainRoute().push(context),
          ),
        ),
      );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final container = _container;
      if (container != null) {
        unawaited(
          container
              .read(editorControllerProvider(widget.projectPath).notifier)
              .saveWorkspace(),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idleCoffeeTimer?.cancel();
    // The Rust watcher runs until it is told to stop: cancelling the Dart
    // subscription alone would leave its thread blocked.
    unawaited(_fsSubscription?.cancel());
    final int? watchId = _watchId;
    if (watchId != null) {
      try {
        stopProjectWatch(id: watchId);
      } catch (error) {
        _log.warning('Could not stop the file watcher: $error');
      }
    }
    // The controller outlives the page (the provider is kept alive), so the
    // pending session is flushed here instead of in the controller disposal.
    final container = _container;
    if (container != null) {
      unawaited(
        container
            .read(editorControllerProvider(widget.projectPath).notifier)
            .saveWorkspace(),
      );
    }
    super.dispose();
  }

  void _openCommandPalette() {
    final crabNotifier = ref.read(crabCompanionControllerProvider.notifier);
    final crabSnapshot = ref.read(crabCompanionControllerProvider);
    final actions = <CommandPaletteAction>[
      ...EditorPage.buildCommandPaletteActions(
        context: context,
        controller: _controller,
        buildController: _buildController,
        projectPath: widget.projectPath,
        projectName: widget.projectName,
        settingsStore: ref.read(settingsStoreProvider),
        toolchainState: ref.read(toolchainControllerProvider),
        toolchainController: ref.read(toolchainControllerProvider.notifier),
      ),
      CommandPaletteAction(
        id: 'easter_crab_dance',
        title: ':crab  Crab Dance',
        description: 'Let the crab celebrate in the corner for a moment',
        category: 'Fun',
        icon: Icons.celebration_rounded,
        onExecute: () {
          HapticFeedback.lightImpact();
          crabNotifier.triggerDance();
        },
      ),
      CommandPaletteAction(
        id: 'easter_captain_outfit',
        title: ':captain  Cargo Cult Outfit',
        description: crabSnapshot.outfit == CrabOutfit.captain
            ? 'Remove the cargo ship captain hat'
            : 'Dress the crab as a cargo ship captain',
        category: 'Fun',
        icon: Icons.directions_boat_rounded,
        onExecute: () {
          crabNotifier.toggleCaptainOutfit();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                ref.read(crabCompanionControllerProvider).outfit ==
                        CrabOutfit.captain
                    ? 'All aboard! Cargo Captain mode enabled.'
                    : 'Captain hat stowed away.',
              ),
              duration: const Duration(seconds: 2),
            ),
          );
        },
      ),
      CommandPaletteAction(
        id: 'easter_retro_mode',
        title: ':retro  Retro Phosphor Mode',
        description: ref.read(themeIdProvider) == AppThemes.retroPhosphor.id
            ? 'Restore your previous IDE theme'
            : 'Switch temporarily to old-school green phosphor',
        category: 'Fun',
        icon: Icons.terminal_rounded,
        onExecute: _toggleRetroPhosphorTheme,
      ),
      CommandPaletteAction(
        id: 'easter_aquarium',
        title: ':aquarium  Crab Aquarium',
        description: 'Open a calm underwater breather with the crab',
        category: 'Fun',
        icon: Icons.water_rounded,
        onExecute: () => CrabAquariumSheet.show(
          context,
          outfit: ref.read(crabCompanionControllerProvider).outfit,
        ),
      ),
    ];

    CommandPaletteDialog.show(context: context, actions: actions);
  }

  void _toggleRetroPhosphorTheme() {
    final currentId = ref.read(themeIdProvider);
    final restoreNotifier = ref.read(retroPreviousThemeIdProvider.notifier);
    final appearance = ref.read(appearanceSettingsProvider.notifier);
    if (currentId == AppThemes.retroPhosphor.id) {
      final previous =
          ref.read(retroPreviousThemeIdProvider) ?? AppThemes.githubDark.id;
      restoreNotifier.set(null);
      appearance.setTheme(previous);
      _controller.setTheme(previous);
    } else {
      restoreNotifier.set(currentId);
      appearance.setTheme(AppThemes.retroPhosphor.id);
      _controller.setTheme(AppThemes.retroPhosphor.id);
    }
  }

  /// Quick Open (Ctrl+P): fuzzy-search and open a project file.
  Future<void> _openQuickOpen() async {
    bool hideDotfiles = true;
    try {
      hideDotfiles = ref.read(editorSettingsProvider).hideDotfiles;
    } catch (_) {
      hideDotfiles = _controller.features.isNotEmpty
          ? ref.read(editorControllerProvider(widget.projectPath)).hideDotfiles
          : true;
    }
    final path = await QuickOpenDialog.show(
      context,
      projectRoot: widget.projectPath,
      hideDotfiles: hideDotfiles,
    );
    if (path != null) await _controller.openFile(path);
  }

  /// Search in the whole project and open the selected match.
  Future<void> _openProjectSearch() => EditorPage.openProjectSearch(
    context,
    controller: _controller,
    projectPath: widget.projectPath,
  );

  /// Open the run configuration editor of the project.
  Future<void> _openRunConfig() =>
      EditorPage.openRunConfig(context, projectPath: widget.projectPath);

  /// Go to Line (Ctrl+G): jump to a line of the active document.
  Future<void> _openGoToLine() async {
    final tab = _controller.activeTab;
    if (tab == null) return;
    final maxLine = tab.content.split('\n').length;
    final line = await GoToLineDialog.show(context, maxLine: maxLine);
    if (line != null) _controller.goToLine(line);
  }

  void _showThemeSelector(BuildContext context) {
    EditorPage.showThemeSelector(
      context,
      _controller,
      onThemeSelected: (selectedId) {
        try {
          ref.read(appearanceSettingsProvider.notifier).setTheme(selectedId);
        } catch (_) {
          _controller.setTheme(selectedId);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final editorState = ref.watch(
          editorControllerProvider(widget.projectPath),
        );
        // A server that recovered must be able to report a later failure
        // with the same message again.
        ref.listen(
          editorControllerProvider(widget.projectPath)
              .select((state) => state.lspStatus),
          (previous, next) {
            if (next != LspStatus.crashed && _dismissedLspError != null) {
              setState(() => _dismissedLspError = null);
            }
          },
        );
        // Apply editor setting toggles live from Riverpod state (never read
        // stale SettingsStore while an async TOML write is still in flight).
        ref.listen(editorSettingsProvider, (previous, next) {
          if (previous == next) return;
          _controller.applyEditorSettings(next);
        });
        ref.listen(appearanceSettingsProvider, (previous, next) {
          if (previous == next) return;
          _controller.applyAppearanceSettings(
            themeId: next.themeId,
            fontSize: next.editorFontSize,
            fontFamily: next.fontFamily,
          );
        });
        ref.listen(rustAnalyzerSettingsProvider, (previous, next) {
          if (previous == next) return;
          _controller.applyRustAnalyzerFeatures(
            inlayHints: next.inlayHintsEnable,
            semanticTokens: next.semanticTokensEnable,
          );
        });
        final (cargoAvailable, analyzerAvailable) = ref.watch(
          toolchainControllerProvider.select(
            (s) => (s.cargoAvailable, s.rustAnalyzerAvailable),
          ),
        );
        final activeTab = editorState.activeTab;
        final hasOpenFiles = editorState.openTabs.isNotEmpty;
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;

        // Only a confirmed missing tool disables an action: while the probe
        // runs (`null`) everything stays enabled.
        final bool cargoMissing = cargoAvailable == false;
        final bool analyzerMissing = analyzerAvailable == false;
        final bool lspReady = !analyzerMissing && editorState.lspStatus.isReady;
        final bool canFormat = lspReady && activeTab?.isRust == true;
        final List<String> missingTools = <String>[
          if (cargoMissing) 'cargo',
          if (analyzerMissing) 'rust-analyzer',
        ];
        final String? lspError =
            editorState.lspStatus.isCrashed &&
                editorState.lspErrorMessage != null &&
                editorState.lspErrorMessage != _dismissedLspError
            ? editorState.lspErrorMessage
            : null;

        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            // Quick open / go to line shortcuts.
            const SingleActivator(LogicalKeyboardKey.keyP, control: true):
                _openQuickOpen,
            const SingleActivator(LogicalKeyboardKey.keyG, control: true):
                _openGoToLine,
            const SingleActivator(
              LogicalKeyboardKey.keyP,
              control: true,
              shift: true,
            ): _openCommandPalette,
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
                unawaited(_saveCurrentFile()),
            const SingleActivator(
              LogicalKeyboardKey.keyS,
              control: true,
              shift: true,
            ): () =>
                unawaited(_saveAllFiles()),
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _controller.openSearch,
            const SingleActivator(
              LogicalKeyboardKey.keyF,
              control: true,
              shift: true,
            ): _openProjectSearch,
            const SingleActivator(
              LogicalKeyboardKey.keyF,
              shift: true,
              alt: true,
            ): () =>
                unawaited(_formatDocument()),
            const SingleActivator(
              LogicalKeyboardKey.space,
              control: true,
            ): () =>
                unawaited(_controller.triggerCompletionsAtCursor()),
            const SingleActivator(LogicalKeyboardKey.f12): () => unawaited(
              EditorPage.goToDefinition(context, controller: _controller),
            ),
            const SingleActivator(LogicalKeyboardKey.f12, shift: true): () =>
                unawaited(
                  EditorPage.findReferences(context, controller: _controller),
                ),
            const SingleActivator(LogicalKeyboardKey.f2): () => unawaited(
              EditorPage.renameSymbol(context, controller: _controller),
            ),
            const SingleActivator(
              LogicalKeyboardKey.period,
              control: true,
            ): () => unawaited(
              EditorPage.showQuickFixAndHover(context, controller: _controller),
            ),
            const SingleActivator(
              LogicalKeyboardKey.keyO,
              control: true,
              shift: true,
            ): () => unawaited(
              EditorPage.showOutline(context, controller: _controller),
            ),
            const SingleActivator(LogicalKeyboardKey.f5): () => unawaited(
              _runCargoCommand(BuildCommand.build, BuildProfile.debug),
            ),
            const SingleActivator(LogicalKeyboardKey.f5, shift: true): () =>
                unawaited(_runProject()),
            const SingleActivator(LogicalKeyboardKey.f5, control: true): () =>
                unawaited(
                  _runCargoCommand(BuildCommand.build, BuildProfile.release),
                ),
            const SingleActivator(
              LogicalKeyboardKey.keyR,
              control: true,
              shift: true,
            ): () =>
                _runLspCommand(restart: true),
          },
          child: Scaffold(
            key: _scaffoldKey,
            drawer: FileTreeDrawer(
              projectRoot: widget.projectPath,
              projectName: widget.projectName,
            ),
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.menu_rounded),
                tooltip: 'Explorer Drawer',
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          activeTab?.filename ?? widget.projectName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontSize: 14.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (activeTab?.isDirty ?? false) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: context.semantics.warning,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (activeTab != null)
                    Text(
                      widget.projectName,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
              actions: [
                IconButton(
                  icon: Icon(
                    Icons.play_arrow_rounded,
                    color: cargoMissing
                        ? colorScheme.onSurfaceVariant
                        : context.semantics.success,
                    size: 22,
                  ),
                  tooltip: cargoMissing
                      ? 'Build & Run (cargo is not installed)'
                      : 'Build & Run',
                  onPressed: cargoMissing ? null : _runProject,
                ),
                IconButton(
                  icon: Icon(
                    Icons.flash_on_rounded,
                    color: context.semantics.warning,
                    size: 20,
                  ),
                  tooltip: 'Command Palette',
                  onPressed: _openCommandPalette,
                ),
                IconButton(
                  icon: const Icon(Icons.terminal_rounded, size: 20),
                  tooltip: 'Toggle Terminal Drawer',
                  onPressed: () {
                    ref
                        .read(terminalWorkspaceControllerProvider.notifier)
                        .toggleDrawer(defaultCwd: widget.projectPath);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
                  tooltip: 'More Editor Actions',
                  onPressed: () async {
                    final val = await EditorActionsSheet.show(
                      context,
                      quickActions: [
                        EditorSheetAction(
                          id: 'save',
                          icon: Icons.save_outlined,
                          label: 'Save',
                          enabled: hasOpenFiles,
                        ),
                        const EditorSheetAction(
                          id: 'save_all',
                          icon: Icons.save_as_outlined,
                          label: 'Save All',
                        ),
                        const EditorSheetAction(
                          id: 'quick_open',
                          icon: Icons.search_rounded,
                          label: 'Quick Open',
                        ),
                        EditorSheetAction(
                          id: 'format',
                          icon: Icons.format_align_left_rounded,
                          label: 'Format',
                          enabled: canFormat,
                        ),
                      ],
                      actions: [
                        EditorSheetAction(
                          id: 'select_all',
                          icon: Icons.select_all_rounded,
                          label: 'Select All',
                          enabled: hasOpenFiles,
                        ),
                        const EditorSheetAction(
                          id: 'search_project',
                          icon: Icons.manage_search_rounded,
                          label: 'Search Project',
                        ),
                        EditorSheetAction(
                          id: 'go_to_line',
                          icon: Icons.format_list_numbered_rounded,
                          label: 'Go to Line',
                          enabled: hasOpenFiles,
                        ),
                        EditorSheetAction(
                          id: 'cargo_check',
                          icon: Icons.check_circle_outline_rounded,
                          label: 'Cargo Check',
                          enabled: !cargoMissing,
                          subtitle: cargoMissing ? 'cargo missing' : null,
                        ),
                        EditorSheetAction(
                          id: 'cargo_clean',
                          icon: Icons.cleaning_services_outlined,
                          label: 'Cargo Clean',
                          enabled: !cargoMissing,
                          subtitle: cargoMissing ? 'cargo missing' : null,
                        ),
                        const EditorSheetAction(
                          id: 'run_config',
                          icon: Icons.tune_rounded,
                          label: 'Run Config',
                        ),
                        const EditorSheetAction(
                          id: 'git_status',
                          icon: Icons.fork_right_rounded,
                          label: 'Git Status',
                        ),
                        const EditorSheetAction(
                          id: 'toolchain_info',
                          icon: Icons.build_circle_outlined,
                          label: 'Toolchain',
                        ),
                        EditorSheetAction(
                          id: 'restart_lsp',
                          icon: Icons.restart_alt_rounded,
                          label: 'Restart LSP',
                          enabled:
                              !editorState.isRestartingLsp && !analyzerMissing,
                          subtitle: analyzerMissing ? 'not installed' : null,
                        ),
                        const EditorSheetAction(
                          id: 'theme',
                          icon: Icons.palette_outlined,
                          label: 'Switch Theme',
                        ),
                        const EditorSheetAction(
                          id: 'layout_sizing',
                          icon: Icons.view_quilt_outlined,
                          label: 'Layout & Sizing',
                        ),
                      ],
                      toggles: [
                        EditorSheetAction(
                          id: 'toggle_lines',
                          icon: Icons.format_list_numbered_rounded,
                          label: 'Line Numbers',
                          isSelected:
                              editorState.features['lineNumbers'] ?? true,
                        ),
                        EditorSheetAction(
                          id: 'toggle_folding',
                          icon: Icons.unfold_less_rounded,
                          label: 'Code Folding',
                          isSelected:
                              editorState.features['codeFolding'] ?? true,
                        ),
                        EditorSheetAction(
                          id: 'toggle_word_wrap',
                          icon: Icons.wrap_text_rounded,
                          label: 'Word Wrap',
                          isSelected: editorState.features['lineWrap'] ?? false,
                        ),
                      ],
                    );
                    if (val == null || !context.mounted) return;
                    switch (val) {
                      case 'save':
                        if (hasOpenFiles) _controller.saveCurrentFile();
                        break;
                      case 'save_all':
                        _controller.saveAllFiles();
                        break;
                      case 'quick_open':
                        _openQuickOpen();
                        break;
                      case 'select_all':
                        _controller.selectAll();
                        break;
                      case 'search_project':
                        _openProjectSearch();
                        break;
                      case 'search':
                        _controller.openSearch();
                        break;
                      case 'go_to_line':
                        _openGoToLine();
                        break;
                      case 'format':
                        _formatDocument();
                        break;
                      case 'cargo_check':
                        _runCargoCommand(BuildCommand.check);
                        break;
                      case 'cargo_clean':
                        _runCargoCommand(BuildCommand.clean);
                        break;
                      case 'run_config':
                        _openRunConfig();
                        break;
                      case 'git_status':
                        GitStatusSheet.show(
                          context: context,
                          repoPath: widget.projectPath,
                        );
                        break;
                      case 'toolchain_info':
                        ToolchainDialog.show(
                          context,
                          settingsStore: ref.read(settingsStoreProvider),
                        );
                        break;
                      case 'restart_lsp':
                        _runLspCommand(restart: true);
                        break;
                      case 'theme':
                        _showThemeSelector(context);
                        break;
                      case 'layout_sizing':
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const LayoutSettingsPage(),
                          ),
                        );
                        break;
                      case 'toggle_lines':
                        final next =
                            !(_controller.features['lineNumbers'] ?? true);
                        try {
                          ref
                              .read(editorSettingsProvider.notifier)
                              .setLineNumbers(next);
                        } catch (_) {
                          _controller.toggleFeature('lineNumbers', next);
                        }
                        break;
                      case 'toggle_folding':
                        final next =
                            !(_controller.features['codeFolding'] ?? true);
                        try {
                          ref
                              .read(editorSettingsProvider.notifier)
                              .setCodeFolding(next);
                        } catch (_) {
                          _controller.toggleFeature('codeFolding', next);
                        }
                        break;
                      case 'toggle_word_wrap':
                        final next =
                            !(_controller.features['lineWrap'] ?? false);
                        try {
                          ref
                              .read(editorSettingsProvider.notifier)
                              .setWordWrap(next);
                        } catch (_) {
                          _controller.toggleFeature('lineWrap', next);
                        }
                        break;
                    }
                  },
                ),
              ],
            ),
            body: SafeArea(
              child: TerminalDrawerHost(
                defaultCwd: widget.projectPath,
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) {
                    _resetIdleCoffeeTimer();
                    ref
                        .read(crabCompanionControllerProvider.notifier)
                        .markUserActivity();
                  },
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          // A missing tool is announced before the user runs into it:
                          // the strip leads to the installer.
                          if (missingTools.isNotEmpty)
                            _buildSetupStrip(context, missingTools),

                          // A language server that failed explains itself and can be
                          // retried instead of leaving a red dot.
                          if (lspError != null)
                            _buildLspErrorBanner(context, lspError),

                          // Open tabs row
                          OpenedTabsBar(projectRoot: widget.projectPath),

                          // Editor main viewport
                          Expanded(
                            child: !hasOpenFiles
                                ? _buildEmptyState(context)
                                : (editorState.isMarkdownPreviewActive &&
                                      activeTab != null &&
                                      activeTab.isMarkdown)
                                ? MarkdownPreviewView(
                                    content: activeTab.content,
                                    themeName: editorState.currentTheme,
                                  )
                                : CodeForgeView(
                                    projectRoot: widget.projectPath,
                                    tab: activeTab!,
                                  ),
                          ),

                          // Accessory symbols bar (only active if an editor tab is open)
                          if (hasOpenFiles &&
                              !editorState.isMarkdownPreviewActive)
                            SymbolBar(projectRoot: widget.projectPath),

                          // Status footer bar
                          EditorStatusFooter(projectRoot: widget.projectPath),
                        ],
                      ),
                      if (ref.watch(
                        crabCompanionControllerProvider.select(
                          (c) => c.danceOverlayVisible,
                        ),
                      ))
                        Positioned(
                          right: 16,
                          bottom: 48,
                          child: GestureDetector(
                            onTap: () => ref
                                .read(crabCompanionControllerProvider.notifier)
                                .dismissDance(),
                            child: Material(
                              color: Theme.of(context).colorScheme.surface
                                  .withValues(alpha: 0.92),
                              elevation: 4,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CrabMascot(
                                      state: CrabState.dancing,
                                      outfit: ref.watch(
                                        crabCompanionControllerProvider.select(
                                          (c) => c.outfit,
                                        ),
                                      ),
                                      size: 38,
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'Crab dance!',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The banner of a language server that failed to start or crashed.
  ///
  /// It carries the native error (which names the missing component) and
  /// offers a retry; dismissing it keeps the editor usable.
  Widget _buildLspErrorBanner(BuildContext context, String message) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: colorScheme.errorContainer,
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.only(left: 14, right: 4, top: 4, bottom: 4),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: colorScheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: () => _runLspCommand(restart: true),
            child: const Text('Retry'),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Dismiss',
            color: colorScheme.onErrorContainer,
            onPressed: () => setState(() => _dismissedLspError = message),
          ),
        ],
      ),
    );
  }

  /// The strip that announces missing tools and leads to the installer.
  Widget _buildSetupStrip(BuildContext context, List<String> missingTools) {
    final colorScheme = Theme.of(context).colorScheme;
    final warning = context.semantics.warning;

    return Material(
      color: warning.withValues(alpha: 0.12),
      child: InkWell(
        onTap: () => const ToolchainRoute().push(context),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: warning.withValues(alpha: 0.3)),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${missingTools.join(' and ')} not installed',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                'Install',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.primary,
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final seasonal = ref.watch(seasonalConfigProvider);
    final crab = ref.watch(crabCompanionControllerProvider);
    final hint = seasonal.effectsEnabled
        ? 'Create something or pick a file from the explorer.\n${seasonal.promptGlyph} ${seasonal.editorEmptyHint}'
        : 'Create something or pick a file from the explorer.';
    return AppEmptyState(
      icon: Icons.code_rounded,
      illustration: CrabMascot(
        state: crab.state == CrabState.failed
            ? CrabState.failed
            : CrabState.idle,
        outfit: crab.outfit,
        size: 62,
        animate: crab.state.isBuilding || crab.state == CrabState.dancing,
      ),
      title: 'No files open',
      subtitle: hint,
      action: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.center,
        children: [
          FilledButton.icon(
            icon: const Icon(Icons.folder_open_rounded, size: 17),
            label: const Text('Open Explorer'),
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.search_rounded, size: 17),
            label: const Text('Quick Open'),
            onPressed: _openQuickOpen,
          ),
        ],
      ),
    );
  }
}
