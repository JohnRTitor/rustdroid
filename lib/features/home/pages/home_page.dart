import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/mascot/crab_companion_controller.dart';
import '../../../core/mascot/crab_painter.dart';
import '../../../core/mascot/crab_state.dart';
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
  int _logoTapCount = 0;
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

  void _handleLogoTap() {
    _logoTapCount++;
    if (_logoTapCount >= 7) {
      _logoTapCount = 0;
      HapticFeedback.mediumImpact();
      ref.read(crabCompanionControllerProvider.notifier).triggerSpaceCrab();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Houston, we have a crab in orbit!'),
            duration: Duration(seconds: 3),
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
    final crab = ref.watch(crabCompanionControllerProvider);
    final recentProjects = projectsState.projects
        .where((p) => p.metadata.archivedAt == null)
        .take(5)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _handleLogoTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: SvgPicture.asset(
                  'assets/branding/rustdroid_logo.svg',
                  fit: BoxFit.contain,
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
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: () async {
              await ref
                  .read(projectsControllerProvider.notifier)
                  .loadProjects();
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
                  AppEntrance(
                    duration: const Duration(milliseconds: 480),
                    slideY: 0.06,
                    scaleBegin: 0.97,
                    child: _GreetingCard(
                      projectCount: activeCount,
                      toolchainReady: rustcReady,
                      rustcVersion: toolchainView.rustcVersion,
                      rustAnalyzerReady: rustAnalyzerReady,
                      seasonal: seasonal,
                      crab: crab,
                      burstTrigger: _burstTrigger,
                      onPromptTap: () => _handleSecretGreetingTap(seasonal),
                      onCrabTickle: () {
                        HapticFeedback.lightImpact();
                        ref
                            .read(crabCompanionControllerProvider.notifier)
                            .tickle();
                      },
                      onProjectsTap: () =>
                          context.go(const ProjectsRoute().location),
                      onBrowseTemplates: _openTemplateHub,
                      onToolchainTap: () =>
                          const ToolchainRoute().push(context),
                    ),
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
                      AppEntrance(
                        delay: const Duration(milliseconds: 120),
                        child: _QuickActionTile(
                          icon: Icons.add_rounded,
                          label: 'New',
                          onTap: _showNewProjectDialog,
                        ),
                      ),
                      AppEntrance(
                        delay: const Duration(milliseconds: 165),
                        child: _QuickActionTile(
                          icon: Icons.terminal_rounded,
                          label: 'Terminal',
                          onTap: widget.onOpenTerminal,
                        ),
                      ),
                      AppEntrance(
                        delay: const Duration(milliseconds: 210),
                        child: _QuickActionTile(
                          icon: Icons.alt_route_rounded,
                          label: 'Clone',
                          onTap: widget.onOpenCloneGit,
                        ),
                      ),
                      AppEntrance(
                        delay: const Duration(milliseconds: 255),
                        child: _QuickActionTile(
                          icon: Icons.api_rounded,
                          label: 'REST API',
                          onTap: () => context.push(const RestRoute().location),
                        ),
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
                      illustration: CrabMascot(
                        state: CrabState.idle,
                        outfit: crab.outfit,
                        size: 56,
                        animate: false,
                      ),
                      title: 'No projects yet',
                      subtitle:
                          'Create a new Cargo project or browse templates.',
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
                    AppEntrance(
                      delay: Duration(milliseconds: 220 + i * 55),
                      slideY: 0.1,
                      child: AppPressableScale(
                        pressedScale: 0.985,
                        child: ProjectListCard(
                          project: recentProjects[i],
                          onTap: () =>
                              widget.onOpenProject?.call(recentProjects[i]),
                        ),
                      ),
                    ),
                  ],
              ],
            ),
          ),
          if (crab.spaceCrabFlightId > 0)
            _SpaceCrabBanner(key: ValueKey(crab.spaceCrabFlightId)),
        ],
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
    required this.crab,
    required this.burstTrigger,
    required this.onPromptTap,
    required this.onCrabTickle,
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
  final CrabSnapshot crab;
  final int burstTrigger;
  final VoidCallback onPromptTap;
  final VoidCallback onCrabTickle;
  final VoidCallback onProjectsTap;
  final VoidCallback onBrowseTemplates;
  final VoidCallback onToolchainTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final timeGreeting = SeasonalConfig.timeGreetingForHour(clock.now().hour);
    final unitLabel = projectCount == 1 ? 'project' : 'projects';
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final cardContent = Container(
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
                          AppEntrance(
                            delay: const Duration(milliseconds: 60),
                            slideY: 0.18,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    '~/crates \$',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: monoStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: semantics.success,
                                    ),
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
                          ),
                          const SizedBox(height: 6),
                          AppEntrance(
                            delay: const Duration(milliseconds: 110),
                            slideY: 0.18,
                            child: Text(
                              timeGreeting,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          AppEntrance(
                            delay: const Duration(milliseconds: 150),
                            slideY: 0.14,
                            child: Text(
                              seasonal.salutation,
                              style: monoStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(height: 4),
                          AppEntrance(
                            delay: const Duration(milliseconds: 195),
                            slideY: 0.14,
                            child: Text(
                              seasonal.tagline,
                              style: monoStyle(
                                fontSize: 11.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _TicklableCrab(
                        state: crab.state,
                        outfit: crab.outfit,
                        onTickle: onCrabTickle,
                      ),
                      const SizedBox(height: 6),
                      AppEntrance(
                        delay: const Duration(milliseconds: 160),
                        scaleBegin: 0.9,
                        child: AppPressableScale(
                          child: Material(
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
                                    vertical: 8,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '$projectCount',
                                        style: monoStyle(
                                          fontSize: 18,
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
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (crab.lastBuildPassed != null ||
                  crab.lastTestsPassed != null ||
                  crab.celebrationMilestone != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    if (crab.lastBuildPassed != null)
                      Text(
                        crab.lastBuildPassed!
                            ? 'Last build: ok ✓'
                            : 'Last build: failed',
                        style: monoStyle(
                          fontSize: 10.5,
                          color: crab.lastBuildPassed!
                              ? semantics.success
                              : semantics.error,
                        ),
                      ),
                    if (crab.lastTestsPassed != null)
                      Text(
                        'Tests: ${crab.lastTestsPassed} passed',
                        style: monoStyle(
                          fontSize: 10.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    Text(
                      'Mood: ${crab.state.moodLabel}',
                      style: monoStyle(
                        fontSize: 10.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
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
                  AppEntrance(
                    delay: const Duration(milliseconds: 220),
                    scaleBegin: 0.92,
                    child: AppStatusBadge(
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
                  ),
                  if (rustAnalyzerReady == true)
                    const AppEntrance(
                      delay: Duration(milliseconds: 270),
                      scaleBegin: 0.92,
                      child: AppStatusBadge(
                        'LSP ready',
                        tone: AppBadgeTone.success,
                        icon: Icons.auto_awesome_rounded,
                      ),
                    )
                  else if (rustAnalyzerReady == false)
                    AppEntrance(
                      delay: const Duration(milliseconds: 270),
                      scaleBegin: 0.92,
                      child: AppStatusBadge(
                        'Setup LSP',
                        tone: AppBadgeTone.warning,
                        icon: Icons.auto_awesome_outlined,
                        onTap: onToolchainTap,
                      ),
                    ),
                  AppEntrance(
                    delay: const Duration(milliseconds: 320),
                    scaleBegin: 0.92,
                    child: AppStatusBadge(
                      'Templates',
                      tone: AppBadgeTone.info,
                      icon: Icons.dashboard_customize_outlined,
                      onTap: onBrowseTemplates,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (disableAnimations) return cardContent;
    return cardContent
        .animate(delay: const Duration(milliseconds: 220))
        .shimmer(
          duration: const Duration(milliseconds: 900),
          color: colorScheme.primary.withValues(alpha: 0.14),
        );
  }
}

/// Interactive hero crab wrapper that bobs gently when idle and reacts with a
/// playful squash/bounce + fleeting giggle bubble whenever the user tickles it.
class _TicklableCrab extends StatefulWidget {
  const _TicklableCrab({
    required this.state,
    required this.outfit,
    required this.onTickle,
  });

  final CrabState state;
  final CrabOutfit outfit;
  final VoidCallback onTickle;

  @override
  State<_TicklableCrab> createState() => _TicklableCrabState();
}

class _TicklableCrabState extends State<_TicklableCrab>
    with SingleTickerProviderStateMixin {
  static const List<String> _giggles = <String>[
    'Hehe!',
    'Stop it!',
    '*snips*',
    'Ticklish!',
    'Ok ok!',
  ];

  late final AnimationController _bounceController;
  Timer? _bubbleTimer;
  int _tapIndex = 0;
  String? _bubbleText;

  @override
  void initState() {
    super.initState();
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void dispose() {
    _bubbleTimer?.cancel();
    _bounceController.dispose();
    super.dispose();
  }

  void _handleTap() {
    widget.onTickle();
    final phrase = _giggles[_tapIndex % _giggles.length];
    _tapIndex++;

    if (!MediaQuery.disableAnimationsOf(context)) {
      _bounceController.forward(from: 0);
    }
    setState(() => _bubbleText = phrase);
    _bubbleTimer?.cancel();
    _bubbleTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _bubbleText = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleTap,
      child: Semantics(
        button: true,
        label: 'Tickle the crab mascot',
        child: SizedBox(
          width: 64,
          height: 54,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerRight,
            children: [
              AnimatedBuilder(
                animation: _bounceController,
                builder: (context, child) {
                  final t = disableAnimations
                      ? 0.0
                      : Curves.elasticOut.transform(_bounceController.value);
                  final scale = _bounceController.isAnimating
                      ? (0.86 + 0.14 * t + (1 - _bounceController.value) * 0.12)
                      : 1.0;
                  return Transform.scale(scale: scale, child: child);
                },
                child: CrabMascot(
                  state: widget.state,
                  outfit: widget.outfit,
                  size: 48,
                  animate: true,
                ),
              ),
              if (_bubbleText != null)
                Positioned(
                  right: 52,
                  top: 0,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: 1,
                      duration: const Duration(milliseconds: 140),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _bubbleText!,
                          style: monoStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpaceCrabBanner extends StatefulWidget {
  const _SpaceCrabBanner({super.key});

  @override
  State<_SpaceCrabBanner> createState() => _SpaceCrabBannerState();
}

class _SpaceCrabBannerState extends State<_SpaceCrabBanner>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_done) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _done = true;
      return;
    }
    _controller ??=
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3600),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _done = true);
          }
        });
    if (!_controller!.isAnimating) _controller!.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_done || controller == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final t = controller.value;
              final x = -48.0 + (constraints.maxWidth + 96.0) * t;
              return Stack(
                children: [
                  Positioned(
                    top: 10 + (t < 0.5 ? t * 14 : (1.0 - t) * 14),
                    left: x,
                    child: const CrabMascot(
                      state: CrabState.floatingSpace,
                      outfit: CrabOutfit.astronaut,
                      size: 40,
                    ),
                  ),
                ],
              );
            },
          );
        },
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
    return AppPressableScale(
      child: Material(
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
      ),
    );
  }
}
