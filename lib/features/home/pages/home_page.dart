import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/services/seasonal_effects.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../core/widgets/seasonal_backdrop.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/project.dart';
import '../../projects/controllers/projects_controller.dart';
import '../../projects/dialogs/import_project_dialog.dart';
import '../../projects/dialogs/new_project_dialog.dart';
import '../../projects/widgets/project_list_card.dart';
import '../../toolchain/controllers/toolchain_controller.dart';

/// Streamlined Home dashboard with a seasonal greeting card,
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
  int _secretTapCount = 0;
  int _burstTrigger = 0;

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

  void _handleSecretGreetingTap(SeasonalConfig seasonal) {
    _secretTapCount++;
    if (_secretTapCount >= 5) {
      _secretTapCount = 0;
      HapticFeedback.lightImpact();
      setState(() => _burstTrigger++);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              seasonal.effectsEnabled
                  ? '${seasonal.promptGlyph} ${seasonal.easterEggToast}'
                  : 'Psst! Tap the version label in Settings 7× to toggle seasons.',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final projectsState = ref.watch(projectsControllerProvider);
    final showBanner = ref.watch(showWelcomeBannerProvider);
    final seasonal = ref.watch(seasonalConfigProvider);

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
              _GreetingCard(
                projectCount: activeCount,
                toolchainReady: rustcReady,
                rustcVersion: toolchainView.rustcVersion,
                rustAnalyzerReady: rustAnalyzerReady,
                seasonal: seasonal,
                burstTrigger: _burstTrigger,
                onPromptTap: () => _handleSecretGreetingTap(seasonal),
                onProjectsTap: () => context.go(const ProjectsRoute().location),
                onBrowseTemplates: _openTemplateHub,
                onToolchainTap: () => const ToolchainRoute().push(context),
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

/// Ambient header, featuring time-of-day greetings, live crate/toolchain telemetry,
/// and seasonal particle easter eggs without duplicating the app title.
class _GreetingCard extends StatelessWidget {
  const _GreetingCard({
    required this.projectCount,
    required this.toolchainReady,
    required this.rustcVersion,
    required this.rustAnalyzerReady,
    required this.seasonal,
    required this.burstTrigger,
    required this.onPromptTap,
    required this.onProjectsTap,
    required this.onBrowseTemplates,
    required this.onToolchainTap,
  });

  final int projectCount;
  final bool toolchainReady;
  final String? rustcVersion;

  /// Whether rust-analyzer is available, `null` while it is not probed yet.
  final bool? rustAnalyzerReady;
  final SeasonalConfig seasonal;
  final int burstTrigger;
  final VoidCallback onPromptTap;
  final VoidCallback onProjectsTap;
  final VoidCallback onBrowseTemplates;
  final VoidCallback onToolchainTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final timeGreeting = SeasonalConfig.timeGreetingForHour(clock.now().hour);
    final unitLabel = projectCount == 1 ? 'project' : 'projects';

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primary.withValues(alpha: 0.14),
            colorScheme.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.primary.withValues(
            alpha:
                seasonal.season == AppSeason.winter && seasonal.effectsEnabled
                ? 0.34
                : 0.24,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SeasonalBackdrop(
        config: seasonal,
        burstTrigger: burstTrigger,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPromptTap,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '~/crates \$',
                                style: monoStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: semantics.success,
                                ),
                              ),
                              if (seasonal.promptGlyph.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Text(
                                  seasonal.promptGlyph,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: seasonal.particleColor.withValues(
                                      alpha: 0.9,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            timeGreeting,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            seasonal.salutation,
                            style: monoStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            seasonal.tagline,
                            style: monoStyle(
                              fontSize: 11.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Material(
                    color: colorScheme.surface.withValues(alpha: 0.65),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onProjectsTap,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 74),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$projectCount',
                                style: monoStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                unitLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                  color: colorScheme.onSurfaceVariant,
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
              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: colorScheme.primary.withValues(alpha: 0.16),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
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
                  AppStatusBadge(
                    'Templates',
                    tone: AppBadgeTone.info,
                    icon: Icons.dashboard_customize_outlined,
                    onTap: onBrowseTemplates,
                  ),
                ],
              ),
            ],
          ),
        ),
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
                Icon(
                  icon,
                  size: context.ui.iconSize + 2,
                  color: colorScheme.primary,
                ),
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
