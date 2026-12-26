import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Go to Line (Ctrl+G) dialog.
///
/// Asks for a 1-based line number and returns it, or `null` when the user
/// cancels. The input is validated against [maxLine] when it is known.
class GoToLineDialog extends StatefulWidget {
  /// The last line of the active document, or `0` when unknown.
  final int maxLine;

  const GoToLineDialog({super.key, required this.maxLine});

  /// Show the dialog. Resolves to the selected line or `null`.
  static Future<int?> show(BuildContext context, {required int maxLine}) {
    return showDialog<int>(
      context: context,
      builder: (ctx) => GoToLineDialog(maxLine: maxLine),
    );
  }

  @override
  State<GoToLineDialog> createState() => _GoToLineDialogState();
}

class _GoToLineDialogState extends State<GoToLineDialog> {
  final TextEditingController _line = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  void _submit() {
    final int? line = int.tryParse(_line.text.trim());
    if (line == null || line < 1) {
      setState(() => _error = 'Enter a line number');
      return;
    }
    if (widget.maxLine > 0 && line > widget.maxLine) {
      setState(() => _error = 'The file has ${widget.maxLine} lines');
      return;
    }
    Navigator.of(context).pop(line);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.format_list_numbered_rounded),
          SizedBox(width: 10),
          Text('Go to Line'),
        ],
      ),
      content: TextField(
        controller: _line,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: 'Line',
          hintText: widget.maxLine > 0
              ? '1 – ${widget.maxLine}'
              : 'Line number',
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Go')),
      ],
    );
  }
}
