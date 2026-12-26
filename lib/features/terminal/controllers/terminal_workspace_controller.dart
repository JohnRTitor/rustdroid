import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:xterm2/xterm.dart' as xterm;

import '../../../app/providers.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../models/ssh_target.dart';
import 'terminal_controller.dart';

part 'terminal_workspace_controller.g.dart';

/// Metadata for one persistent terminal tab kept alive across navigation.
@immutable
class TerminalTabEntry {
  const TerminalTabEntry({
    required this.tabId,
    required this.title,
    required this.args,
    required this.cwd,
    this.isSsh = false,
  });

  final int tabId;
  final String title;
  final TerminalArgs args;
  final String cwd;
  final bool isSsh;
}

/// Observable state of the app-wide persistent terminal workspace and drawer.
@immutable
class TerminalWorkspaceState {
  const TerminalWorkspaceState({
    this.tabs = const <TerminalTabEntry>[],
    this.activeTabId,
    this.isDrawerOpen = false,
    this.drawerHeightFraction = 0.42,
  });

  final List<TerminalTabEntry> tabs;
  final int? activeTabId;
  final bool isDrawerOpen;
  final double drawerHeightFraction;

  TerminalTabEntry? get activeTab {
    if (tabs.isEmpty) return null;
    if (activeTabId != null) {
      for (final tab in tabs) {
        if (tab.tabId == activeTabId) return tab;
      }
    }
    return tabs.first;
  }

  int get activeTabIndex {
    final active = activeTab;
    if (active == null) return 0;
    final idx = tabs.indexOf(active);
    return idx >= 0 ? idx : 0;
  }

  TerminalWorkspaceState copyWith({
    List<TerminalTabEntry>? tabs,
    int? activeTabId,
    bool clearActiveTabId = false,
    bool? isDrawerOpen,
    double? drawerHeightFraction,
  }) {
    return TerminalWorkspaceState(
      tabs: tabs ?? this.tabs,
      activeTabId: clearActiveTabId ? null : (activeTabId ?? this.activeTabId),
      isDrawerOpen: isDrawerOpen ?? this.isDrawerOpen,
      drawerHeightFraction: drawerHeightFraction ?? this.drawerHeightFraction,
    );
  }
}

/// Keep-alive controller owning all open terminal tabs and the VS Code-style
/// bottom drawer state.
///
/// Leaving [TerminalPage] or collapsing the drawer never kills or disposes a
/// tab's [TerminalController]; only [closeAndKillTab] / [killAllTabs] stops
/// the underlying PTY session.
@Riverpod(keepAlive: true)
class TerminalWorkspaceController extends _$TerminalWorkspaceController {
  int _nextTabId = 1;
  int _localTabCounter = 1;
  bool _isDisposed = false;

  final Map<int, xterm.TerminalController> _viewControllers =
      <int, xterm.TerminalController>{};

  SettingsStore? _settings;
  String? _homeDir;
  Future<void>? _envFuture;

  @override
  TerminalWorkspaceState build() {
    _isDisposed = false;
    ref.onDispose(() {
      _isDisposed = true;
      for (final controller in _viewControllers.values) {
        controller.dispose();
      }
      _viewControllers.clear();
    });
    return const TerminalWorkspaceState();
  }

  Future<void> _ensureEnvLoaded() {
    return _envFuture ??= _loadEnv();
  }

  Future<void> _loadEnv() async {
    try {
      _settings = ref.read(settingsStoreProvider);
    } catch (_) {
      _settings = null;
    }
    try {
      _homeDir = (await getApplicationSupportDirectory()).path;
    } catch (_) {
      _homeDir = null;
    }
  }

  /// Resolves the starting PWD for generic terminal opens, honoring
  /// `terminal.default_cwd` from settings when it points to an existing dir.
  String resolveDefaultCwd(String fallbackCwd) {
    SettingsStore? settings = _settings;
    if (settings == null) {
      try {
        settings = ref.read(settingsStoreProvider);
        _settings = settings;
      } catch (_) {}
    }
    final override = settings?.terminalDefaultCwd.trim() ?? '';
    if (override.isNotEmpty) {
      try {
        if (Directory(override).existsSync()) {
          return override;
        }
      } catch (_) {}
    }
    return fallbackCwd;
  }

  /// Updates the displayed working directory metadata for [tabId].
  void updateTabCwd(int tabId, String cwd) {
    final trimmed = cwd.trim();
    if (trimmed.isEmpty) return;
    final idx = state.tabs.indexWhere((t) => t.tabId == tabId);
    if (idx < 0 || state.tabs[idx].cwd == trimmed) return;
    final nextTabs = List<TerminalTabEntry>.of(state.tabs);
    final old = nextTabs[idx];
    nextTabs[idx] = TerminalTabEntry(
      tabId: old.tabId,
      title: old.title,
      args: old.args,
      cwd: trimmed,
      isSsh: old.isSsh,
    );
    state = state.copyWith(tabs: List<TerminalTabEntry>.unmodifiable(nextTabs));
  }

  /// Returns (creating if needed) the persistent xterm selection/scroll
  /// controller for [tabId].
  xterm.TerminalController viewControllerFor(int tabId) {
    return _viewControllers.putIfAbsent(tabId, xterm.TerminalController.new);
  }

  /// Opens an existing matching tab or creates a new local terminal tab.
  TerminalTabEntry openOrCreateLocalTab({
    required String cwd,
    String? title,
    String? command,
    Map<String, String> env = const <String, String>{},
    bool forceNew = false,
    bool openDrawer = false,
  }) {
    final normalizedCwd = cwd.trim().isEmpty ? '.' : cwd.trim();
    final hasCommand = command != null && command.isNotEmpty;

    if (!forceNew && !hasCommand) {
      for (final tab in state.tabs) {
        if (!tab.isSsh && tab.cwd == normalizedCwd) {
          state = state.copyWith(
            activeTabId: tab.tabId,
            isDrawerOpen: openDrawer ? true : state.isDrawerOpen,
          );
          return tab;
        }
      }
      if (state.tabs.isNotEmpty) {
        final active = state.activeTab ?? state.tabs.first;
        state = state.copyWith(
          activeTabId: active.tabId,
          isDrawerOpen: openDrawer ? true : state.isDrawerOpen,
        );
        return active;
      }
    }

    return createLocalTab(
      cwd: normalizedCwd,
      title: title,
      command: command,
      env: env,
      openDrawer: openDrawer,
    );
  }

  /// Always creates a brand-new local terminal tab and starts its PTY session.
  TerminalTabEntry createLocalTab({
    required String cwd,
    String? title,
    String? command,
    Map<String, String> env = const <String, String>{},
    bool openDrawer = false,
  }) {
    SettingsStore? settings = _settings;
    if (settings == null) {
      try {
        settings = ref.read(settingsStoreProvider);
        _settings = settings;
      } catch (_) {}
    }

    final int tabId = _nextTabId++;
    final args = TerminalArgs(
      tabId: tabId,
      target: LocalTerminalTarget(
        cwd: cwd,
        command: command,
        env: env,
      ),
      initialFontSize: settings?.terminalFontSize ?? 13.0,
      initialFontFamily: monoFamilyFor(
        settings?.fontFamily ?? 'jetBrainsMono',
      ),
      initialShowExtraKeys: settings?.showExtraKeys ?? true,
      initialCursorBlink: settings?.cursorBlink ?? true,
      initialThemeId:
          settings?.terminalTheme ?? SettingsStore.defaultTerminalThemeId,
    );

    final entry = TerminalTabEntry(
      tabId: tabId,
      title: title ?? 'Term ${_localTabCounter++}',
      args: args,
      cwd: cwd,
    );

    state = state.copyWith(
      tabs: List<TerminalTabEntry>.unmodifiable(<TerminalTabEntry>[
        ...state.tabs,
        entry,
      ]),
      activeTabId: tabId,
      isDrawerOpen: openDrawer ? true : state.isDrawerOpen,
    );
    _startTab(entry);
    return entry;
  }

  /// Creates and starts a new SSH terminal tab.
  TerminalTabEntry createSshTab(
    SshConnection connection, {
    String fallbackCwd = '.',
    bool openDrawer = false,
  }) {
    SettingsStore? settings = _settings;
    if (settings == null) {
      try {
        settings = ref.read(settingsStoreProvider);
        _settings = settings;
      } catch (_) {}
    }

    final target = SshTerminalTarget(connection.target);
    final int tabId = _nextTabId++;
    final args = TerminalArgs(
      tabId: tabId,
      target: target,
      initialFontSize: settings?.terminalFontSize ?? 13.0,
      initialFontFamily: monoFamilyFor(
        settings?.fontFamily ?? 'jetBrainsMono',
      ),
      initialShowExtraKeys: settings?.showExtraKeys ?? true,
      initialCursorBlink: settings?.cursorBlink ?? true,
      initialThemeId:
          settings?.terminalTheme ?? SettingsStore.defaultTerminalThemeId,
    );

    final entry = TerminalTabEntry(
      tabId: tabId,
      title: target.label,
      args: args,
      cwd: fallbackCwd,
      isSsh: true,
    );

    state = state.copyWith(
      tabs: List<TerminalTabEntry>.unmodifiable(<TerminalTabEntry>[
        ...state.tabs,
        entry,
      ]),
      activeTabId: tabId,
      isDrawerOpen: openDrawer ? true : state.isDrawerOpen,
    );
    _startTab(
      entry,
      sshPassword: connection.password,
      sshPassphrase: connection.passphrase,
    );
    return entry;
  }

  void _startTab(
    TerminalTabEntry entry, {
    String? sshPassword,
    String? sshPassphrase,
  }) {
    unawaited(
      _ensureEnvLoaded().whenComplete(() {
        if (_isDisposed) return;
        if (!state.tabs.any((t) => t.tabId == entry.tabId)) return;
        final controller = ref.read(
          terminalControllerProvider(entry.args).notifier,
        );
        controller
          ..configure(
            homeDir: _homeDir,
            gitUserName: _settings?.gitAuthorName,
            gitUserEmail: _settings?.gitAuthorEmail,
            sshPassword: sshPassword,
            sshPassphrase: sshPassphrase,
          )
          ..startSession();
      }),
    );
  }

  /// Selects an existing tab by [tabId].
  void selectTab(int tabId) {
    if (!state.tabs.any((t) => t.tabId == tabId)) return;
    state = state.copyWith(activeTabId: tabId);
  }

  /// Explicitly kills the PTY session for [tabId], disposes its controller,
  /// and removes the tab.
  void closeAndKillTab(int tabId) {
    final index = state.tabs.indexWhere((t) => t.tabId == tabId);
    if (index < 0) return;

    final removed = state.tabs[index];
    final nextTabs = List<TerminalTabEntry>.of(state.tabs)..removeAt(index);

    final viewController = _viewControllers.remove(tabId);
    viewController?.dispose();

    int? nextActiveId;
    if (nextTabs.isNotEmpty) {
      if (state.activeTabId == tabId) {
        final nextIndex = index >= nextTabs.length ? nextTabs.length - 1 : index;
        nextActiveId = nextTabs[nextIndex].tabId;
      } else {
        nextActiveId = state.activeTabId;
      }
    }

    state = state.copyWith(
      tabs: List<TerminalTabEntry>.unmodifiable(nextTabs),
      activeTabId: nextActiveId,
      clearActiveTabId: nextTabs.isEmpty,
      isDrawerOpen: nextTabs.isEmpty ? false : state.isDrawerOpen,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed) return;
      ref.invalidate(terminalControllerProvider(removed.args));
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Kills every open terminal session and closes the drawer.
  void killAllTabs() {
    final existing = List<TerminalTabEntry>.of(state.tabs);
    for (final controller in _viewControllers.values) {
      controller.dispose();
    }
    _viewControllers.clear();

    state = state.copyWith(
      tabs: const <TerminalTabEntry>[],
      clearActiveTabId: true,
      isDrawerOpen: false,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed) return;
      for (final tab in existing) {
        ref.invalidate(terminalControllerProvider(tab.args));
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void openDrawer() {
    if (state.tabs.isEmpty) return;
    if (!state.isDrawerOpen) {
      state = state.copyWith(isDrawerOpen: true);
    }
  }

  void closeDrawer() {
    if (state.isDrawerOpen) {
      state = state.copyWith(isDrawerOpen: false);
    }
  }

  /// Toggles the integrated terminal drawer, creating a tab for [defaultCwd]
  /// if none exists yet.
  void toggleDrawer({required String defaultCwd}) {
    if (state.isDrawerOpen) {
      closeDrawer();
      return;
    }
    if (state.tabs.isEmpty) {
      createLocalTab(cwd: defaultCwd, openDrawer: true);
      return;
    }
    openDrawer();
  }

  void setDrawerHeightFraction(double fraction) {
    final clamped = fraction.clamp(0.2, 0.85);
    if ((clamped - state.drawerHeightFraction).abs() < 0.001) return;
    state = state.copyWith(drawerHeightFraction: clamped);
  }
}
