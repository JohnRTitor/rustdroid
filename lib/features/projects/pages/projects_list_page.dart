import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/project.dart';
import '../controllers/projects_controller.dart';
import '../dialogs/import_project_dialog.dart';
import '../dialogs/new_project_dialog.dart';
import '../widgets/project_list_card.dart';

/// Clean searchable, filterable list of all RustDroid workspaces.
class ProjectsListPage extends ConsumerStatefulWidget {
  final ValueChanged<ProjectInfo>? onOpenProject;

  const ProjectsListPage({super.key, this.onOpenProject});

  @override
  ConsumerState<ProjectsListPage> createState() => _ProjectsListPageState();
}

class _ProjectsListPageState extends ConsumerState<ProjectsListPage> {
  final _searchController = TextEditingController();

  ProjectsController get _controller =>
      ref.read(projectsControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(projectsControllerProvider.notifier).loadProjects();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final state = ref.watch(projectsControllerProvider);
    final projects = state.filteredProjects;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Projects'),
            Text(
              '${projects.length} ${projects.length == 1 ? 'workspace' : 'workspaces'}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.file_download_outlined, size: 20),
            tooltip: 'Import Project',
            onPressed: _showImportDialog,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton.filled(
              style: IconButton.styleFrom(
                minimumSize: const Size(42, 42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 22),
              tooltip: 'New Project',
              onPressed: _showNewProjectDialog,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          AppSearchFilterBar<ProjectFilter>(
            controller: _searchController,
            hintText: 'Search projects…',
            onChanged: _controller.setSearchQuery,
            selectedChip: state.filter,
            onChipSelected: _controller.setFilter,
            chips: [
              AppFilterChipItem(
                value: ProjectFilter.all,
                label: 'All (${state.unarchivedCount})',
              ),
              AppFilterChipItem(
                value: ProjectFilter.pinned,
                icon: Icons.push_pin_rounded,
                label: 'Pinned (${state.pinnedCount})',
              ),
              AppFilterChipItem(
                value: ProjectFilter.archived,
                icon: Icons.archive_outlined,
                label: 'Archived (${state.archivedCount})',
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _controller.loadProjects,
              child: state.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : projects.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 300,
                          child: AppEmptyState(
                            icon: Icons.folder_open_rounded,
                            title: 'No projects found',
                            subtitle: state.searchQuery.isEmpty
                                ? 'Create or import a Cargo workspace to get started.'
                                : 'Try a different search term or filter.',
                            action: state.searchQuery.isEmpty
                                ? FilledButton.icon(
                                    onPressed: _showNewProjectDialog,
                                    icon: const Icon(
                                      Icons.add_rounded,
                                      size: 17,
                                    ),
                                    label: const Text('New Project'),
                                  )
                                : null,
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: projects.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final project = projects[index];
                        return ProjectListCard(
                          project: project,
                          onTap: () => widget.onOpenProject?.call(project),
                          trailing: _buildMenu(context, project),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenu(BuildContext context, ProjectInfo p) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      icon: Icon(
        Icons.more_vert_rounded,
        size: 19,
        color: colorScheme.onSurfaceVariant,
      ),
      onSelected: (val) async {
        switch (val) {
          case 'pin':
            await _controller.togglePin(p);
          case 'archive':
            await _controller.toggleArchive(p);
          case 'export':
            final savedPath = await _controller.exportZipToFile(p);
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  savedPath != null
                      ? 'Saved ZIP to $savedPath'
                      : 'Failed to export zip',
                ),
                action: savedPath != null
                    ? SnackBarAction(
                        label: 'Copy Path',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: savedPath));
                        },
                      )
                    : null,
              ),
            );
          case 'share':
            final result = await _controller.shareZip(p);
            if (!context.mounted) return;
            if (result.path == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(result.shareError ?? 'Failed to export ZIP'),
                ),
              );
            } else if (result.shareError != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'ZIP saved to ${result.path}, but share failed: ${result.shareError}',
                  ),
                  action: SnackBarAction(
                    label: 'Copy Path',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: result.path!));
                    },
                  ),
                ),
              );
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Exported and shared ZIP: ${result.path}'),
                  action: SnackBarAction(
                    label: 'Copy Path',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: result.path!));
                    },
                  ),
                ),
              );
            }
          case 'delete':
            final confirm = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Delete Project?'),
                content: Text(
                  'Permanently delete "${p.metadata.name}" and its files?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Delete'),
                  ),
                ],
              ),
            );
            if (confirm == true) await _controller.deleteProject(p);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'pin',
          child: Row(
            children: [
              Icon(
                p.metadata.pin != null
                    ? Icons.push_pin_outlined
                    : Icons.push_pin_rounded,
                size: 17,
              ),
              const SizedBox(width: 10),
              Text(p.metadata.pin != null ? 'Unpin' : 'Pin'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'archive',
          child: Row(
            children: [
              Icon(
                p.metadata.archivedAt != null
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
                size: 17,
              ),
              const SizedBox(width: 10),
              Text(p.metadata.archivedAt != null ? 'Unarchive' : 'Archive'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'export',
          child: Row(
            children: [
              Icon(Icons.download_rounded, size: 17),
              SizedBox(width: 10),
              Text('Export ZIP'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.share_rounded, size: 17),
              SizedBox(width: 10),
              Text('Share Project'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(
                Icons.delete_outline_rounded,
                size: 17,
                color: colorScheme.error,
              ),
              const SizedBox(width: 10),
              Text('Delete', style: TextStyle(color: colorScheme.error)),
            ],
          ),
        ),
      ],
    );
  }
}
