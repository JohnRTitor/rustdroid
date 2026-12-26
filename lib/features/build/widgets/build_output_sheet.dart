import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/build.dart';

/// Bottom sheet displaying Cargo build output log and clickable compiler errors.
class BuildOutputSheet extends StatefulWidget {
  final BuildResult result;
  final String commandName;
  final ValueChanged<CompilerMessage>? onSelectMessage;

  const BuildOutputSheet({
    super.key,
    required this.result,
    required this.commandName,
    this.onSelectMessage,
  });

  static Future<void> show({
    required BuildContext context,
    required BuildResult result,
    required String commandName,
    ValueChanged<CompilerMessage>? onSelectMessage,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => BuildOutputSheet(
        result: result,
        commandName: commandName,
        onSelectMessage: onSelectMessage,
      ),
    );
  }

  @override
  State<BuildOutputSheet> createState() => _BuildOutputSheetState();
}

class _BuildOutputSheetState extends State<BuildOutputSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantics = context.semantics;
    final res = widget.result;
    final statusColor = res.outcome.success
        ? semantics.success
        : semantics.error;

    return SafeArea(
      child: Container(
        height: MediaQuery.of(context).size.height * 0.65,
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      res.outcome.success
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                      color: statusColor,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    widget.commandName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      res.outcome.success ? 'SUCCESS' : 'FAILED',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: statusColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${res.outcome.durationMs} ms',
                    style: monoStyle(
                      color: colorScheme.outline,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Tab bar
            TabBar(
              controller: _tabController,
              tabs: [
                Tab(
                  icon: const Icon(Icons.bug_report_outlined, size: 18),
                  text: 'Messages (${res.messages.length})',
                ),
                const Tab(
                  icon: Icon(Icons.terminal_rounded, size: 18),
                  text: 'Raw Output',
                ),
              ],
            ),

            // Tab Views
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // Compiler Messages
                  res.messages.isEmpty
                      ? Center(
                          child: Text(
                            res.outcome.success
                                ? 'No errors or warnings emitted.'
                                : 'Build failed with no structured messages.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          itemCount: res.messages.length,
                          itemBuilder: (context, index) {
                            final msg = res.messages[index];
                            final isErr = msg.level == CompilerLevel.error;
                            final msgColor = isErr
                                ? semantics.error
                                : semantics.warning;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: msgColor.withValues(alpha: 0.08),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(
                                    color: msgColor.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  leading: Icon(
                                    isErr
                                        ? Icons.error_rounded
                                        : Icons.warning_amber_rounded,
                                    color: msgColor,
                                  ),
                                  title: Text(
                                    msg.message,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${msg.filePath ?? "unknown"}:${msg.range.start.line}:${msg.range.start.column}',
                                    style: monoStyle(
                                      fontSize: 11,
                                      color: colorScheme.outline,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(context);
                                    widget.onSelectMessage?.call(msg);
                                  },
                                ),
                              ),
                            );
                          },
                        ),

                  // Raw Console Log
                  Container(
                    color: colorScheme.surfaceContainerLowest,
                    width: double.infinity,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: SelectableText(
                        res.rawOutput.isEmpty
                            ? '(No output produced)'
                            : res.rawOutput,
                        style: monoStyle(
                          fontSize: 12,
                          color: colorScheme.onSurface,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
