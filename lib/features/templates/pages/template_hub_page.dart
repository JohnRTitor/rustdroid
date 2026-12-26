import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/project.dart';
import '../../projects/dialogs/new_project_dialog.dart';
import '../controllers/template_hub_controller.dart';
import '../models/template_catalog.dart';

/// Gallery of built-in and community project templates.
///
/// Supports both standalone navigation and [embedded] rendering inside [HubPage].
class TemplateHubPage extends ConsumerStatefulWidget {
  final ValueChanged<ProjectTemplate>? onTemplateSelected;
  final ValueChanged<ProjectInfo>? onProjectCreated;
  final bool embedded;

  const TemplateHubPage({
    super.key,
    this.onTemplateSelected,
    this.onProjectCreated,
    this.embedded = false,
  });

  @override
  ConsumerState<TemplateHubPage> createState() => _TemplateHubPageState();
}

class _TemplateHubPageState extends ConsumerState<TemplateHubPage> {
  TemplateHubController get _controller =>
      ref.read(templateHubControllerProvider.notifier);
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(templateHubControllerProvider).templates.isEmpty) {
        _controller.loadTemplates();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _syncTemplates() async {
    final synced = await _controller.syncRemoteTemplates();
    if (!mounted) return;
    final message = synced
        ? 'The template catalog is up to date.'
        : _controller.syncErrorMessage ??
              'The remote template index could not be read.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openContributionUrl() async {
    final uri = Uri.parse(kTemplateContributionUrl);
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    await Clipboard.setData(
      const ClipboardData(text: kTemplateContributionUrl),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
  }

  void _showContributeDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Contribute a Template'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Fork the index repository, add your Cargo project and manifest entry, and open a pull request.',
                style: TextStyle(fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      kTemplateContributionUrl,
                      style: monoStyle(
                        fontSize: 11.5,
                        color: Theme.of(dialogContext).colorScheme.primary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    tooltip: 'Open in browser',
                    onPressed: _openContributionUrl,
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showTemplateDetails(ProjectTemplate template) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _TemplateDetailsSheet(
        template: template,
        primaryLabel: widget.onProjectCreated != null
            ? 'Create Project'
            : 'Use Template',
        onPrimaryAction: () {
          Navigator.of(sheetContext).pop();
          _useTemplate(template);
        },
      ),
    );
  }

  void _useTemplate(ProjectTemplate template) {
    if (widget.onProjectCreated != null) {
      NewProjectDialog.show(
        context,
        initialTemplateId: template.id,
        initialTemplate: template,
        onProjectCreated: widget.onProjectCreated,
      );
      return;
    }
    widget.onTemplateSelected?.call(template);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(templateHubControllerProvider);
    final templates = state.visibleTemplates;
    final error = state.errorMessage;
    final colorScheme = Theme.of(context).colorScheme;

    final body = Column(
      children: [
        AppSearchFilterBar<String?>(
          controller: _searchController,
          hintText: 'Search templates…',
          onChanged: _controller.setSearchQuery,
          selectedChip: _controller.selectedCategory,
          onChipSelected: _controller.selectCategory,
          chips: [
            const AppFilterChipItem(value: null, label: 'All'),
            ..._controller.categories.map(
              (c) => AppFilterChipItem(value: c, label: c),
            ),
          ],
        ),
        if (widget.embedded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
            child: Row(
              children: [
                Text(
                  '${templates.length} templates',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                if (state.isSyncing)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _syncTemplates,
                    icon: const Icon(Icons.sync_rounded, size: 15),
                    label: const Text('Sync', style: TextStyle(fontSize: 12)),
                  ),
                IconButton(
                  icon: const Icon(Icons.volunteer_activism_outlined, size: 17),
                  tooltip: 'Contribute a Template',
                  visualDensity: VisualDensity.compact,
                  onPressed: _showContributeDialog,
                ),
              ],
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colorScheme.error.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 16,
                    color: colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _controller.loadTemplates,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: _controller.isLoading && templates.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : templates.isEmpty
              ? const AppEmptyState(
                  icon: Icons.dashboard_customize_outlined,
                  title: 'No matching templates',
                  subtitle: 'Try another filter or sync the catalog.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: templates.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _buildTemplateCard(templates[index]),
                ),
        ),
      ],
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Template Hub'),
        actions: [
          if (state.isSyncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.sync_rounded, size: 20),
              tooltip: 'Sync Remote Templates',
              onPressed: _syncTemplates,
            ),
          IconButton(
            icon: const Icon(Icons.volunteer_activism_outlined, size: 19),
            tooltip: 'Contribute a Template',
            onPressed: _showContributeDialog,
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildTemplateCard(ProjectTemplate template) {
    final colorScheme = Theme.of(context).colorScheme;
    final metaParts = <String>[
      if (template.author.isNotEmpty) template.author,
      if (template.tags.isNotEmpty) template.tags.take(3).join(', '),
    ];

    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showTemplateDetails(template),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      template.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                        color: colorScheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (template.category.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    AppStatusBadge(
                      template.category,
                      tone: AppBadgeTone.info,
                      uppercase: true,
                    ),
                  ],
                  if (template.isRemote) ...[
                    const SizedBox(width: 5),
                    const AppStatusBadge(
                      'REMOTE',
                      tone: AppBadgeTone.success,
                    ),
                  ],
                ],
              ),
              if (template.description.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  template.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      metaParts.join(' · '),
                      style: monoStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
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

class _TemplateDetailsSheet extends StatelessWidget {
  final ProjectTemplate template;
  final VoidCallback onPrimaryAction;
  final String primaryLabel;

  const _TemplateDetailsSheet({
    required this.template,
    required this.onPrimaryAction,
    required this.primaryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final subtitleParts = [
      if (template.category.isNotEmpty) template.category,
      if (template.author.isNotEmpty) 'by ${template.author}',
    ];

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetHeader(
              title: template.name,
              subtitle: subtitleParts.join(' · '),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      template.description.isEmpty
                          ? 'This template does not describe itself.'
                          : template.description,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurface,
                        height: 1.45,
                      ),
                    ),
                    if (template.tags.isNotEmpty) ...[
                      const AppSectionHeader('Tags'),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: template.tags
                            .map((t) => AppStatusBadge(t))
                            .toList(),
                      ),
                    ],
                    if (template.files.isNotEmpty) ...[
                      const AppSectionHeader('Files Created'),
                      AppGroupedCard(
                        children: template.files
                            .map(
                              (file) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.description_outlined,
                                      size: 14,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        file,
                                        style: monoStyle(fontSize: 12),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (template.isRemote) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: colorScheme.error.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Remote template archives cannot be downloaded yet. '
                                'Choose a built-in template to scaffold a project.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onErrorContainer,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const Key('template-hub-primary-action'),
                        onPressed: template.isRemote ? null : onPrimaryAction,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          template.isRemote
                              ? 'Unavailable (Remote)'
                              : primaryLabel,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
