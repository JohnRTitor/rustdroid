import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/app_paths_service.dart';
import '../../features/terminal/widgets/terminal_drawer.dart';

/// Persistent 4-tab bottom navigation shell for RustDroid's top-level pages.
///
/// Full-screen workspaces (Editor, Terminal, REST Tester, Toolchain Manager,
/// File Viewer, and Settings sub-pages) push onto the root navigator above this
/// shell so coding always gets the full viewport height.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onDestinationSelected(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final defaultCwd =
        AppPathsService.currentOrNull?.projectsRoot.path ?? '.';
    return Scaffold(
      body: TerminalDrawerHost(
        defaultCwd: defaultCwd,
        child: navigationShell,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colorScheme.outlineVariant, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: _onDestinationSelected,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder_rounded),
              label: 'Projects',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label: 'Hub',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
