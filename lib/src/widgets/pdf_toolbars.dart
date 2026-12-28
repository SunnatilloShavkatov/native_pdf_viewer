import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_view_labels.dart';

/// Actions for selected text.
class PdfSelectionToolbar extends StatelessWidget {
  const new({
    super.key,
    required this.labels,
    required this.onCopy,
    required this.onHighlight,
    required this.onSelectAll,
    required this.onClear,
  });

  final PdfViewLabels labels;
  final VoidCallback onCopy;
  final VoidCallback onHighlight;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => _ToolbarShell(
    children: <Widget>[
      IconButton(tooltip: labels.copy, icon: const Icon(Icons.copy), onPressed: onCopy),
      IconButton(tooltip: labels.highlight, icon: const Icon(Icons.highlight), onPressed: onHighlight),
      IconButton(tooltip: labels.selectAll, icon: const Icon(Icons.select_all), onPressed: onSelectAll),
      IconButton(tooltip: labels.clear, icon: const Icon(Icons.close), onPressed: onClear),
    ],
  );
}

/// Actions for a tapped highlight.
class PdfHighlightToolbar extends StatelessWidget {
  const new({super.key, required this.labels, required this.onDelete, required this.onClose});

  final PdfViewLabels labels;
  final VoidCallback onDelete;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => _ToolbarShell(
    children: <Widget>[
      IconButton(tooltip: labels.deleteHighlight, icon: const Icon(Icons.delete_outline), onPressed: onDelete),
      IconButton(tooltip: labels.close, icon: const Icon(Icons.close), onPressed: onClose),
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
