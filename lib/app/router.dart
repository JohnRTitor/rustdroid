import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/services/app_paths_service.dart';
import '../features/editor/pages/editor_page.dart';
import '../features/file_viewer/pages/file_viewer_page.dart';
import '../features/git/dialogs/git_clone_dialog.dart';
import '../features/git/pages/git_page.dart';
import '../features/github/pages/github_page.dart';
import '../features/home/pages/home_page.dart';
import '../features/hub/pages/hub_page.dart';
import '../features/projects/controllers/projects_controller.dart';
import '../features/projects/pages/projects_list_page.dart';
import '../features/rest_client/pages/rest_client_page.dart';
import '../features/settings/pages/settings_page.dart';
import '../features/templates/pages/template_hub_page.dart';
import '../features/terminal/pages/terminal_page.dart';
import '../features/toolchain/pages/toolchain_manager_page.dart';
import 'providers.dart';
import 'routes.dart';
import 'widgets/app_shell.dart';

part 'router.g.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);

/// The router of the app.
///
/// Top-level destinations live inside the 4-tab [AppShell] (`Home`, `Projects`,
/// `Hub`, `Settings`). Focused workspaces (`Editor`, `Terminal`, `REST Tester`,
/// `Toolchain Manager`, `File Viewer`) push onto [_rootNavigatorKey] above the
/// shell so coding always has full screen height.
@Riverpod(keepAlive: true)
GoRouter router(Ref ref) {
  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: const HomeRoute().location,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => HomePage(
                  onOpenProject: (project) => EditorRoute(
                    projectPath: project.path,
                    projectName: project.metadata.name,
                  ).push(context),
                  onOpenTerminal: () => const TerminalRoute().push(context),
                  onOpenCloneGit: () => GitCloneDialog.show(
                    context: context,
                    onCloned: (_) => ref
                        .read(projectsControllerProvider.notifier)
                        .loadProjects(),
                  ),
                  onOpenGithub: () => const GithubRoute().push(context),
                  onOpenSettings: () => const SettingsRoute().push(context),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/projects',
                builder: (context, state) => ProjectsListPage(
                  onOpenProject: (project) => EditorRoute(
                    projectPath: project.path,
                    projectName: project.metadata.name,
                  ).push(context),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/hub',
                builder: (context, state) => HubPage(
                  onProjectCreated: (project) => EditorRoute(
                    projectPath: project.path,
                    projectName: project.metadata.name,
                  ).push(context),
                  onProjectCloned: (_) => ref
                      .read(projectsControllerProvider.notifier)
                      .loadProjects(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const SettingsPage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/templates',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => TemplateHubPage(
          onProjectCreated: (project) => EditorRoute(
            projectPath: project.path,
            projectName: project.metadata.name,
          ).push(context),
        ),
      ),
      GoRoute(
        path: '/git',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final q = state.uri.queryParameters;
          final projectPath = q['project-path'] ?? q['projectPath'];
          if (projectPath == null || projectPath.isEmpty) {
            return const MissingRouteArgument(
              message: 'Open a project to inspect Git.',
            );
          }
          final tab = int.tryParse(q['tab'] ?? '') ?? 0;
          return GitPage(
            projectPath: projectPath,
            projectName: q['project-name'] ?? q['projectName'],
            initialTab: tab,
          );
        },
      ),
      GoRoute(
        path: '/github',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => GithubPage(
          onProjectCloned: (_) =>
              ref.read(projectsControllerProvider.notifier).loadProjects(),
        ),
      ),
      GoRoute(
        path: '/editor',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final q = state.uri.queryParameters;
          // Accept canonical kebab-case query keys from routes.dart plus camelCase fallbacks.
          final projectPath = q['project-path'] ?? q['projectPath'];
          final projectName = q['project-name'] ?? q['projectName'];
          final initialFiles =
              state.uri.queryParametersAll['initial-files'] ??
              state.uri.queryParametersAll['initialFiles'] ??
              const <String>[];
          if (projectPath == null ||
              projectPath.isEmpty ||
              projectName == null ||
              projectName.isEmpty) {
            return const MissingRouteArgument(
              message: 'Open a project to edit it.',
            );
          }
          return EditorPage(
            projectPath: projectPath,
            projectName: projectName,
            initialFiles: initialFiles,
          );
        },
      ),
      GoRoute(
        path: '/terminal',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final q = state.uri.queryParameters;
          final defaultCwd =
              AppPathsService.currentOrNull?.projectsRoot.path ?? '.';
          final requestedCwd = q['cwd'];
          final isGenericOpen =
              requestedCwd == null ||
              requestedCwd.isEmpty ||
              requestedCwd == '.';
          if (!isGenericOpen) {
            return TerminalPage(
              cwd: requestedCwd,
              title: q['title'] ?? 'Terminal',
              initialCommand: q['command'],
            );
          }
          return Consumer(
            builder: (context, ref, _) {
              String cwd = defaultCwd;
              try {
                final override = ref
                    .read(settingsStoreProvider)
                    .terminalDefaultCwd
                    .trim();
                if (override.isNotEmpty && Directory(override).existsSync()) {
                  cwd = override;
                }
              } catch (_) {}
              return TerminalPage(
                cwd: cwd,
                title: q['title'] ?? 'Terminal',
                initialCommand: q['command'],
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/toolchain',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) => ToolchainManagerPage(
            settingsStore: ref.watch(settingsStoreProvider),
          ),
        ),
      ),
      GoRoute(
        path: '/rest',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const RestClientPage(),
      ),
      GoRoute(
        path: '/viewer',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final path = state.uri.queryParameters['path'];
          if (path == null || path.isEmpty) {
            return const MissingRouteArgument(
              message: 'Open a file to view it.',
            );
          }
          return FileViewerPage(path: path);
        },
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
}
