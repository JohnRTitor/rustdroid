import 'package:material_ui/material_ui.dart';

import '../../../src/rust/api/project.dart';
import '../../github/pages/github_page.dart';
import '../../templates/pages/template_hub_page.dart';

enum HubTab { templates, github }

/// Unified discovery destination combining Template Hub and GitHub Hub under
/// a single segmented AppBar switch.
class HubPage extends StatefulWidget {
  const HubPage({
    super.key,
    this.initialTab = HubTab.templates,
    this.onProjectCreated,
    this.onProjectCloned,
  });

  final HubTab initialTab;
  final ValueChanged<ProjectInfo>? onProjectCreated;
  final ValueChanged<String>? onProjectCloned;

  @override
  State<HubPage> createState() => _HubPageState();
}

class _HubPageState extends State<HubPage> {
  late HubTab _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hub'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            color: colorScheme.surface,
            child: SegmentedButton<HubTab>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: HubTab.templates,
                  icon: Icon(Icons.dashboard_customize_outlined, size: 18),
                  label: Text('Templates'),
                ),
                ButtonSegment(
                  value: HubTab.github,
                  icon: Icon(Icons.hub_outlined, size: 18),
                  label: Text('GitHub'),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
        ),
      ),
      body: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.025, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: _tab == HubTab.templates
            ? TemplateHubPage(
                key: const ValueKey(HubTab.templates),
                embedded: true,
                onProjectCreated: widget.onProjectCreated,
              )
            : GithubPage(
                key: const ValueKey(HubTab.github),
                embedded: true,
                onProjectCloned: widget.onProjectCloned,
              ),
      ),
    );
  }
}
