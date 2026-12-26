import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../controllers/git_controller.dart';
import '../dialogs/git_commit_detail_sheet.dart';
import 'git_graph_painter.dart';
import 'git_helpers.dart';

/// Searchable, filterable, paginated commit history with graph and ref chips.
class GitHistoryView extends ConsumerStatefulWidget {
  const GitHistoryView({super.key, required this.repoPath});

  final String repoPath;

  @override
  ConsumerState<GitHistoryView> createState() => _GitHistoryViewState();
}

class _GitHistoryViewState extends ConsumerState<GitHistoryView> {
  final _searchController = TextEditingController();
  Timer? _debounce;

  GitController get _controller => ref.read(gitControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(gitControllerProvider).historyQuery;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      _controller.loadHistory(
        repoPath: widget.repoPath,
        reset: true,
        search: query,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gitControllerProvider);
    final history = state.history;
    final rows = computeGitGraphRows(history);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search message, author, or hash...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            _controller.loadHistory(
                              repoPath: widget.repoPath,
                              reset: true,
                              search: '',
                            );
                          },
                        ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text(
                        'HEAD',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      selected:
                          !state.historyAllRefs && state.historyRefName == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _controller.loadHistory(
                        repoPath: widget.repoPath,
                        reset: true,
                        allRefs: false,
                        clearRefName: true,
                      ),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text(
                        'All Branches',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      selected: state.historyAllRefs,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _controller.loadHistory(
                        repoPath: widget.repoPath,
                        reset: true,
                        allRefs: true,
                        clearRefName: true,
                      ),
                    ),
                    for (final b in state.branches.where((b) => !b.isRemote))
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(
                            b.name,
                            style: monoStyle(fontSize: 11),
                          ),
                          selected:
                              !state.historyAllRefs &&
                              state.historyRefName == b.name,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _controller.loadHistory(
                            repoPath: widget.repoPath,
                            reset: true,
                            allRefs: false,
                            refName: b.name,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (state.isLoadingHistory)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: history.isEmpty
              ? AppEmptyState(
                  icon: Icons.history_rounded,
                  title: state.historyError ?? 'No commits found',
                  subtitle: state.historyQuery.isNotEmpty
                      ? 'Try clearing your search filter.'
                      : null,
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: history.length + (state.hasMoreHistory ? 1 : 0),
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    if (index == history.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: OutlinedButton.icon(
                            onPressed: state.isLoadingHistory
                                ? null
                                : () => _controller.loadHistory(
                                    repoPath: widget.repoPath,
                                    reset: false,
                                  ),
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('Load more commits'),
                          ),
                        ),
                      );
                    }
                    final commit = history[index];
                    return InkWell(
                      onTap: () => GitCommitDetailSheet.show(
                        context: context,
                        repoPath: widget.repoPath,
                        commit: commit,
                      ),
                      child: SizedBox(
                        height: commit.refs.isEmpty ? 54 : 68,
                        child: Row(
                          children: [
                            GitGraph(
                              rows: rows,
                              index: index,
                              height: commit.refs.isEmpty ? 54 : 68,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    commit.message.isEmpty
                                        ? '(no message)'
                                        : commit.message,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Text(
                                        commit.id,
                                        style: monoStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: context.semantics.info,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          '${commit.author} · ${GitHelpers.formatRelativeTime(commit.timestampSecs.toInt())}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (commit.refs.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          for (final refName in commit.refs)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                right: 4,
                                              ),
                                              child: AppStatusBadge(
                                                refName,
                                                tone: refName.contains('/')
                                                    ? AppBadgeTone.info
                                                    : AppBadgeTone.success,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
