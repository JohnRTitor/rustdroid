import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/project.dart';
import '../../templates/controllers/template_hub_controller.dart';
import '../../templates/models/template_catalog.dart';
import '../../templates/pages/template_hub_page.dart';
import '../controllers/projects_controller.dart';

/// Android-first modal bottom sheet for creating a new Rust/Cargo project.
class NewProjectDialog extends ConsumerStatefulWidget {
  /// Optional template id from the Template Hub.
  final String? initialTemplateId;

  /// Optional resolved template model (carries its [ProjectType]).
  final ProjectTemplate? initialTemplate;

  final ValueChanged<ProjectInfo>? onProjectCreated;

  const NewProjectDialog({
    super.key,
    this.initialTemplateId,
    this.initialTemplate,
    this.onProjectCreated,
  });

  /// Presents the new-project configurator as a modal bottom sheet.
  static Future<ProjectInfo?> show(
    BuildContext context, {
    String? initialTemplateId,
    ProjectTemplate? initialTemplate,
    ValueChanged<ProjectInfo>? onProjectCreated,
  }) {
    return showModalBottomSheet<ProjectInfo>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NewProjectDialog(
        initialTemplateId: initialTemplateId,
        initialTemplate: initialTemplate,
        onProjectCreated: onProjectCreated,
      ),
    );
  }

  @override
  ConsumerState<NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends ConsumerState<NewProjectDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();

  TemplateHubController get _templateController =>
      ref.read(templateHubControllerProvider.notifier);

  ProjectTemplate? _selectedTemplateModel;
  ProjectType _selectedType = ProjectType.binary;
  RustEdition _selectedEdition = RustEdition.e2024;
  String _selectedTemplate = kDefaultTemplateId;
  bool _initializeGit = true;
  bool _isGenerating = false;
  String _generatorStatus = 'Configuring Cargo project scaffolding...';

  @override
  void initState() {
    super.initState();

    final initialTemplate = widget.initialTemplate;
    if (initialTemplate != null) {
      _selectedTemplateModel = initialTemplate;
      _selectedTemplate = initialTemplate.id;
      _selectedType = initialTemplate.projectType;
    } else {
      final initialTemplateId = widget.initialTemplateId;
      if (initialTemplateId != null && initialTemplateId.isNotEmpty) {
        _selectedTemplate = initialTemplateId;
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(templateHubControllerProvider).templates.isEmpty) {
        _templateController.loadTemplates();
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  ProjectTemplate? get _selectedTemplateInfo =>
      _selectedTemplateModel ??
      _templateController.templateById(_selectedTemplate);

  ProjectType get _projectType {
    final template = _selectedTemplateInfo;
    if (template != null) return template.projectType;
    return _selectedType;
  }

  String get _templateName {
    final template = _selectedTemplateInfo;
    if (template != null) return template.name;
    if (_selectedTemplate == kDefaultTemplateId) return 'Standard Hello World';
    return _selectedTemplate;
  }

  String get _templateDescription {
    final template = _selectedTemplateInfo;
    if (template != null) return template.description;
    if (_selectedTemplate == kDefaultTemplateId) {
      return 'A plain Cargo project without any extra dependency.';
    }
    return 'The template "$_selectedTemplate" is not part of the catalog.';
  }

  String _projectTypeLabel(ProjectType type) => switch (type) {
    ProjectType.binary => 'Binary',
    ProjectType.library_ => 'Library',
    ProjectType.workspace => 'Workspace',
  };

  String _editionBadgeLabel(RustEdition edition) => switch (edition) {
    RustEdition.e2024 => 'Rust 2024 (Default)',
    RustEdition.e2021 => 'Rust 2021',
    RustEdition.e2018 => 'Rust 2018',
    RustEdition.e2015 => 'Rust 2015',
  };

  Future<void> _browseTemplates() async {
    final selected = await Navigator.of(context).push<ProjectTemplate>(
      MaterialPageRoute(
        builder: (routeContext) => TemplateHubPage(
          onTemplateSelected: (template) =>
              Navigator.of(routeContext).pop(template),
        ),
      ),
    );

    if (selected == null || !mounted) return;
    setState(() {
      _selectedTemplate = selected.id;
      _selectedTemplateModel = selected;
      _selectedType = selected.projectType;
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isGenerating = true;
      _generatorStatus = 'Configuring Cargo project scaffolding...';
    });

    final name = _nameController.text.trim();
    final templateId = _selectedTemplate == kDefaultTemplateId
        ? null
        : _selectedTemplate;

    final project = await ref
        .read(projectsControllerProvider.notifier)
        .createProject(
          name: name,
          projectType: _projectType,
          edition: _selectedEdition,
          initializeGit: _initializeGit,
          author: null,
          customTemplateId: templateId,
        );

    if (!mounted) return;
    if (project != null) {
      Navigator.of(context).pop(project);
      widget.onProjectCreated?.call(project);
    } else {
      setState(() => _isGenerating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ref.read(projectsControllerProvider).errorMessage ??
                'Failed to create project',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Material(
            color: colorScheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSheetHeader(
                    title: 'New Rust Project',
                    subtitle: 'Configure Cargo project scaffold',
                    leading: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.code_rounded,
                        size: 18,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      tooltip: 'Close',
                      onPressed: _isGenerating
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _nameController,
                              autofocus: true,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (!_isGenerating) _submit();
                              },
                              decoration: const InputDecoration(
                                labelText: 'Project Name',
                                hintText: 'e.g. my_awesome_crate',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(Icons.folder_outlined),
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'Project name is required';
                                }
                                final valid = RegExp(
                                  r'^[a-zA-Z0-9_][a-zA-Z0-9_\-]*$',
                                ).hasMatch(val.trim());
                                if (!valid) {
                                  return 'Start with a letter, digit, or _; use letters, digits, _, and -';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 18),
                            const _FieldLabel(label: 'PROJECT TYPE'),
                            const SizedBox(height: 8),
                            Consumer(
                              builder: (context, ref, _) {
                                ref.watch(templateHubControllerProvider);
                                final template = _selectedTemplateInfo;
                                final currentType = _projectType;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: SegmentedButton<ProjectType>(
                                        showSelectedIcon: false,
                                        segments: const [
                                          ButtonSegment<ProjectType>(
                                            value: ProjectType.binary,
                                            label: Text(
                                              'Binary',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          ButtonSegment<ProjectType>(
                                            value: ProjectType.library_,
                                            label: Text(
                                              'Library',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          ButtonSegment<ProjectType>(
                                            value: ProjectType.workspace,
                                            label: Text(
                                              'Workspace',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                        selected: <ProjectType>{currentType},
                                        onSelectionChanged: template == null
                                            ? (selection) {
                                                if (selection.isNotEmpty) {
                                                  setState(
                                                    () => _selectedType =
                                                        selection.first,
                                                  );
                                                }
                                              }
                                            : null,
                                      ),
                                    ),
                                    if (template != null) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Defined by the selected template',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 18),
                            _FieldLabel(
                              label: 'EDITION',
                              trailing: AppStatusBadge(
                                _editionBadgeLabel(_selectedEdition),
                                tone: AppBadgeTone.info,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<RustEdition>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment<RustEdition>(
                                    value: RustEdition.e2024,
                                    label: Text('2024'),
                                  ),
                                  ButtonSegment<RustEdition>(
                                    value: RustEdition.e2021,
                                    label: Text('2021'),
                                  ),
                                  ButtonSegment<RustEdition>(
                                    value: RustEdition.e2018,
                                    label: Text('2018'),
                                  ),
                                  ButtonSegment<RustEdition>(
                                    value: RustEdition.e2015,
                                    label: Text('2015'),
                                  ),
                                ],
                                selected: <RustEdition>{_selectedEdition},
                                onSelectionChanged: (selection) {
                                  if (selection.isNotEmpty) {
                                    setState(
                                      () => _selectedEdition = selection.first,
                                    );
                                  }
                                },
                              ),
                            ),
                            const SizedBox(height: 18),
                            _FieldLabel(
                              label: 'TEMPLATE',
                              trailing: TextButton.icon(
                                onPressed: _browseTemplates,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(
                                  Icons.dashboard_customize_outlined,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Browse Templates…',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Consumer(
                              builder: (context, ref, _) {
                                ref.watch(templateHubControllerProvider);
                                return Material(
                                  color: colorScheme.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(12),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: _browseTemplates,
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: colorScheme.outlineVariant,
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: colorScheme.surface,
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              border: Border.all(
                                                color:
                                                    colorScheme.outlineVariant,
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.widgets_outlined,
                                              size: 18,
                                              color: colorScheme.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        _templateName,
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontSize: 13.5,
                                                        ),
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    AppStatusBadge(
                                                      _projectTypeLabel(
                                                        _projectType,
                                                      ),
                                                      tone:
                                                          AppBadgeTone.neutral,
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  _templateDescription,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                    height: 1.35,
                                                  ),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 20,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text(
                                'Initialize local Git repository',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              subtitle: Text(
                                'Generates .gitignore and runs git init',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              value: _initializeGit,
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _initializeGit = val);
                                }
                              },
                              controlAffinity: ListTileControlAffinity.leading,
                            ),
                            if (_isGenerating) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colorScheme.outlineVariant,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _generatorStatus,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: colorScheme.outlineVariant),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: _isGenerating
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _isGenerating ? null : _submit,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Create Project'),
                          ),
                        ),
                      ],
                    ),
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

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}
