import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/project.dart';
import '../../projects/controllers/projects_controller.dart';
import '../../projects/dialogs/import_project_dialog.dart';
import '../../projects/dialogs/new_project_dialog.dart';
import '../../projects/widgets/project_list_card.dart';
import '../../toolchain/controllers/toolchain_controller.dart';

/// Streamlined Home dashboard with a compact, dismissible live welcome banner,
/// non-duplicated quick actions, and recent project cards.
class HomePage extends ConsumerStatefulWidget {
  final ValueChanged<ProjectInfo>? onOpenProject;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenCloneGit;
  final VoidCallback? onOpenGithub;
  final VoidCallback? onOpenSettings;

  const HomePage({
    super.key,
    this.onOpenProject,
    this.onOpenTerminal,
    this.onOpenCloneGit,
    this.onOpenGithub,
    this.onOpenSettings,
  });

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(projectsControllerProvider.notifier).loadProjects();
      ref.read(toolchainControllerProvider.notifier).loadToolchainInfo();
    });
  }

  void _showNewProjectDialog() {
    NewProjectDialog.show(
      context,
      onProjectCreated: (p) => widget.onOpenProject?.call(p),
    );
  }

  void _showImportDialog() {
    showDialog(
      context: context,
      builder: (_) => ImportProjectDialog(
        onProjectImported: (p) => widget.onOpenProject?.call(p),
      ),
    );
  }

  void _openTemplateHub() {
    context.push(const TemplatesRoute().location);
  }

  void _dismissBanner() {
    ref.read(showWelcomeBannerProvider.notifier).setVisible(false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(
            'Banner hidden. Re-enable in Settings → Appearance.',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () =>
                ref.read(showWelcomeBannerProvider.notifier).setVisible(true),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final projectsState = ref.watch(projectsControllerProvider);
    final showBanner = ref.watch(showWelcomeBannerProvider);

    // Only the displayed fields are watched: a toolchain download in the
    // background must not rebuild the whole home dashboard.
    final toolchainView = ref.watch(
      toolchainControllerProvider.select(
        (s) => (
          rustcReady: s.rustcUsable,
          rustAnalyzerReady: s.isProbed ? s.rustAnalyzerUsable : null,
          isLoading: s.isLoading,
          isProbed: s.isProbed,
          rustcVersion: s.toolchainInfo?.rustc.version,
        ),
      ),
    );

    // `null` means "not probed yet": the badges stay neutral instead of
    // claiming a tool is ready (or missing) before the probe answered.
    final bool rustcReady = toolchainView.rustcReady;
    final bool? rustAnalyzerReady = toolchainView.rustAnalyzerReady;

    final activeCount = projectsState.unarchivedCount;
    final recentProjects = projectsState.projects
        .where((p) => p.metadata.archivedAt == null)
        .take(5)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(
                Icons.code_rounded,
                color: colorScheme.primary,
                size: 17,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'RustDroid',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.terminal_rounded, size: 20),
            tooltip: 'Terminal',
            onPressed: widget.onOpenTerminal,
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined, size: 20),
            tooltip: 'Import Project',
            onPressed: _showImportDialog,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(projectsControllerProvider.notifier).loadProjects();
          await ref
              .read(toolchainControllerProvider.notifier)
              .loadToolchainInfo(force: true);
        },
        child: ListView(
          // Keep pull-to-refresh reachable when the content is shorter than
          // the viewport (empty or few projects).
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (showBanner) ...[
              _WelcomeBanner(
                projectCount: activeCount,
                toolchainReady: rustcReady,
                rustcVersion: toolchainView.rustcVersion,
                rustAnalyzerReady: rustAnalyzerReady,
                onBrowseTemplates: _openTemplateHub,
                onToolchainTap: () => const ToolchainRoute().push(context),
                onDismiss: _dismissBanner,
              ),
              const SizedBox(height: 12),
            ] else ...[
              // Minimal live status strip when banner is disabled
              InkWell(
                onTap: () => const ToolchainRoute().push(context),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: rustcReady
                              ? semantics.success
                              : semantics.warning,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          rustcReady
                              ? '${toolchainView.rustcVersion ?? "Toolchain ready"} · $activeCount ${activeCount == 1 ? "project" : "projects"}'
                              : toolchainView.isLoading
                              ? 'Checking toolchain… · $activeCount ${activeCount == 1 ? "project" : "projects"}'
                              : !toolchainView.isProbed
                              ? 'Toolchain status unknown · $activeCount ${activeCount == 1 ? "project" : "projects"}'
                              : 'Toolchain setup required · $activeCount ${activeCount == 1 ? "project" : "projects"}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        'Manage',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            const AppSectionHeader(
              'Quick Actions',
              padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final useTwoColumns =
                    constraints.maxWidth < 400 ||
                    context.ui.uiSize == AppUiSize.large;
                final tiles = <Widget>[
                  _QuickActionTile(
                    icon: Icons.add_rounded,
                    label: 'New',
                    onTap: _showNewProjectDialog,
                  ),
                  _QuickActionTile(
                    icon: Icons.terminal_rounded,
                    label: 'Terminal',
                    onTap: widget.onOpenTerminal,
                  ),
                  _QuickActionTile(
                    icon: Icons.alt_route_rounded,
                    label: 'Clone',
                    onTap: widget.onOpenCloneGit,
                  ),
                  _QuickActionTile(
                    icon: Icons.api_rounded,
                    label: 'REST API',
                    onTap: () => context.push(const RestRoute().location),
                  ),
                ];
                if (useTwoColumns) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: tiles[0]),
                          const SizedBox(width: 8),
                          Expanded(child: tiles[1]),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: tiles[2]),
                          const SizedBox(width: 8),
                          Expanded(child: tiles[3]),
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    for (int i = 0; i < tiles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: tiles[i]),
                    ],
                  ],
                );
              },
            ),

            AppSectionHeader(
              'Recent Projects',
              padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
              trailing: TextButton(
                onPressed: () => context.go(const ProjectsRoute().location),
                child: const Text('View all'),
              ),
            ),

            if (recentProjects.isEmpty)
              Container(
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: AppEmptyState(
                  icon: Icons.folder_open_rounded,
                  title: 'No projects yet',
                  subtitle: 'Create a new Cargo project or browse templates.',
                  action: FilledButton.icon(
                    onPressed: _showNewProjectDialog,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('New Project'),
                  ),
                ),
              )
            else
              for (int i = 0; i < recentProjects.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                ProjectListCard(
                  project: recentProjects[i],
                  onTap: () => widget.onOpenProject?.call(recentProjects[i]),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

/// Compact blue-tinted hero banner preserving RustDroid's signature welcome
/// aesthetic while removing marketing bloat and showing real live telemetry.
class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({
    required this.projectCount,
    required this.toolchainReady,
    required this.rustcVersion,
    required this.rustAnalyzerReady,
    required this.onBrowseTemplates,
    required this.onToolchainTap,
    required this.onDismiss,
  });

  final int projectCount;
  final bool toolchainReady;
  final String? rustcVersion;

  /// Whether rust-analyzer is available, `null` while it is not probed yet.
  final bool? rustAnalyzerReady;
  final VoidCallback onBrowseTemplates;
  final VoidCallback onToolchainTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final projectLabel =
        '$projectCount ${projectCount == 1 ? 'project' : 'projects'}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primary.withValues(alpha: 0.16),
            colorScheme.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.rocket_launch_rounded,
                  color: colorScheme.primary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome to RustDroid',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      'On-device Rust IDE',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, size: context.ui.iconSize),
                tooltip: 'Hide welcome banner',
                color: colorScheme.onSurfaceVariant,
                onPressed: onDismiss,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AppStatusBadge(
                projectLabel,
                tone: AppBadgeTone.info,
                icon: Icons.folder_outlined,
              ),
              AppStatusBadge(
                toolchainReady
                    ? (rustcVersion ?? 'rustc ready')
                    : 'Setup rustc',
                tone: toolchainReady
                    ? AppBadgeTone.success
                    : AppBadgeTone.warning,
                icon: toolchainReady
                    ? Icons.check_circle_outline_rounded
                    : Icons.build_circle_outlined,
                onTap: onToolchainTap,
              ),
              if (rustAnalyzerReady == true)
                const AppStatusBadge(
                  'LSP ready',
                  tone: AppBadgeTone.success,
                  icon: Icons.auto_awesome_rounded,
                )
              else if (rustAnalyzerReady == false)
                AppStatusBadge(
                  'Setup LSP',
                  tone: AppBadgeTone.warning,
                  icon: Icons.auto_awesome_outlined,
                  onTap: onToolchainTap,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onBrowseTemplates,
              icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
              label: const Text('Browse Templates'),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: context.ui.iconSize + 2, color: colorScheme.primary),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: context.ui.labelFontSize + 0.5,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
