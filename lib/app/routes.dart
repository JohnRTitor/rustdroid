import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// Base class for typed route locations resolved by the single route table in
/// `lib/app/router.dart`.
abstract class AppRoute {
  /// Creates a route.
  const AppRoute();

  /// The URI location for this route (including encoded query parameters).
  String get location;

  /// Navigates to [location], replacing the current route stack.
  void go(BuildContext context) => context.go(location);

  /// Pushes [location] onto the navigator stack.
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  /// Replaces the current route with [location].
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  /// Replaces the current route with [location] without changing history.
  void replace(BuildContext context) => context.replace(location);

  /// Builds a URI string with [path] and optional [queryParameters].
  static String buildLocation(
    String path, [
    Map<String, Object?>? queryParameters,
  ]) {
    final filtered = <String, dynamic>{
      if (queryParameters != null)
        for (final entry in queryParameters.entries)
          if (entry.value != null) entry.key: entry.value,
    };
    return Uri(
      path: path,
      queryParameters: filtered.isEmpty ? null : filtered,
    ).toString();
  }
}

/// The home dashboard.
class HomeRoute extends AppRoute {
  /// Creates the home route.
  const HomeRoute();

  @override
  String get location => '/';
}

/// The list of the projects.
class ProjectsRoute extends AppRoute {
  /// Creates the projects route.
  const ProjectsRoute();

  @override
  String get location => '/projects';
}

/// The template hub.
class TemplatesRoute extends AppRoute {
  /// Creates the template hub route.
  const TemplatesRoute();

  @override
  String get location => '/templates';
}

/// The code editor.
///
/// The project is passed as query parameters so a deep link (or a route
/// restored after the Android process death) reopens the editor, unlike the
/// old `$extra` argument which does not survive a process restart.
class EditorRoute extends AppRoute {
  /// Creates the editor route.
  const EditorRoute({
    this.projectPath,
    this.projectName,
    this.initialFiles = const <String>[],
  });

  /// The directory of the project.
  final String? projectPath;

  /// The display name of the project.
  final String? projectName;

  /// The files that are opened after the workspace was restored.
  final List<String> initialFiles;

  @override
  String get location => AppRoute.buildLocation('/editor', {
    'project-path': projectPath,
    'project-name': projectName,
    if (initialFiles.isNotEmpty) 'initial-files': initialFiles,
  });
}

/// The terminal.
class TerminalRoute extends AppRoute {
  /// Creates the terminal route.
  const TerminalRoute({this.cwd = '.', this.title = 'Terminal', this.command});

  /// The working directory of the shell.
  final String cwd;

  /// The title of the terminal tab.
  final String title;

  /// The command that is typed into the shell once it starts.
  final String? command;

  @override
  String get location => AppRoute.buildLocation('/terminal', {
    if (cwd != '.') 'cwd': cwd,
    if (title != 'Terminal') 'title': title,
    'command': command,
  });
}

/// The full-screen Git workspace.
class GitRoute extends AppRoute {
  /// Creates the Git workspace route.
  const GitRoute({
    required this.projectPath,
    this.projectName,
    this.initialTab = 0,
  });

  /// The directory of the Git repository.
  final String projectPath;

  /// Optional display name of the project.
  final String? projectName;

  /// Initial tab index (`0` changes, `1` history, `2` branches, `3` manage).
  final int initialTab;

  @override
  String get location => AppRoute.buildLocation('/git', {
    'project-path': projectPath,
    'project-name': projectName,
    if (initialTab != 0) 'tab': '$initialTab',
  });
}

/// The GitHub hub.
class GithubRoute extends AppRoute {
  /// Creates the GitHub route.
  const GithubRoute();

  @override
  String get location => '/github';
}

/// The toolchain manager.
class ToolchainRoute extends AppRoute {
  /// Creates the toolchain route.
  const ToolchainRoute();

  @override
  String get location => '/toolchain';
}

/// The settings.
class SettingsRoute extends AppRoute {
  /// Creates the settings route.
  const SettingsRoute();

  @override
  String get location => '/settings';
}

/// The REST API tester.
class RestRoute extends AppRoute {
  /// Creates the REST tester route.
  const RestRoute();

  @override
  String get location => '/rest';
}

/// The universal file viewer.
class ViewerRoute extends AppRoute {
  /// Creates the file viewer route.
  const ViewerRoute({this.path});

  /// The absolute path of the file to show.
  final String? path;

  @override
  String get location => AppRoute.buildLocation('/viewer', {'path': path});
}

/// Shown when a route was opened without its argument (for example a deep
/// link to the editor without a project).
class MissingRouteArgument extends StatelessWidget {
  /// Creates the fallback page of [message].
  const MissingRouteArgument({super.key, required this.message});

  /// The explanation shown to the user.
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => const HomeRoute().go(context),
                child: const Text('Go to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
