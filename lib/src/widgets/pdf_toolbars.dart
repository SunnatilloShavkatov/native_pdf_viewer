import 'package:material_ui/material_ui.dart';

/// Actions for selected text.
class PdfSelectionToolbar extends StatelessWidget {
  const new({
    super.key,
    required this.onCopy,
    required this.onHighlight,
    required this.onSelectAll,
    required this.onClear,
  });

  final VoidCallback onCopy;
  final VoidCallback onHighlight;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => _ToolbarShell(
    children: <Widget>[
      IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: onCopy),
      IconButton(tooltip: 'Highlight', icon: const Icon(Icons.highlight), onPressed: onHighlight),
      IconButton(tooltip: 'Select all', icon: const Icon(Icons.select_all), onPressed: onSelectAll),
      IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: onClear),
    ],
  );
}

/// Actions for a tapped highlight.
class PdfHighlightToolbar extends StatelessWidget {
  const new({super.key, required this.onDelete, required this.onClose});

  final VoidCallback onDelete;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => _ToolbarShell(
    children: <Widget>[
      IconButton(tooltip: 'Delete highlight', icon: const Icon(Icons.delete_outline), onPressed: onDelete),
      IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: onClose),
    ],
  );
}

class _ToolbarShell extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 4,
    borderRadius: BorderRadius.circular(24),
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Row(mainAxisSize: MainAxisSize.min, children: children),
  );
}
