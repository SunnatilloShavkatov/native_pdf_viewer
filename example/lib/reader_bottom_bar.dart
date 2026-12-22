import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

/// Page buttons, a slider through the book, and the page number. A tap on the number asks for a page.
class ReaderBottomBar extends StatefulWidget {
  const new({super.key, required this.controller, required this.pageCount});

  final PdfViewController controller;
  final int pageCount;

  @override
  State<ReaderBottomBar> createState() => _ReaderBottomBarState();
}

class _ReaderBottomBarState extends State<ReaderBottomBar> {
  /// Page under the finger, or null when the slider is not dragged. The book moves when the finger is lifted.
  int? _dragged;

  Future<void> _askPage() async {
    final int? page = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => GoToPageDialog(pageCount: widget.pageCount),
    );
    if (page != null && widget.controller.isAttached) {
      widget.controller.jumpToPage(page);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    elevation: 3,
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, Widget? child) => _bar(widget.controller.currentPage),
      ),
    ),
  );

  Widget _bar(int current) {
    final int last = widget.pageCount - 1;
    final int page = _dragged ?? current;
    return Row(
      children: <Widget>[
        IconButton(
          tooltip: 'Previous page',
          icon: const Icon(Icons.chevron_left),
          onPressed: current > 0 ? widget.controller.previousPage : null,
        ),
        Expanded(
          child: last < 1
              ? const SizedBox.shrink()
              : Slider(
                  max: last.toDouble(),
                  value: page.clamp(0, last).toDouble(),
                  semanticFormatterCallback: (double value) => 'Page ${value.round() + 1}',
                  onChanged: (double value) => setState(() => _dragged = value.round()),
                  onChangeEnd: (double value) {
                    setState(() => _dragged = null);
                    widget.controller.jumpToPage(value.round());
                  },
                ),
        ),
        TextButton(onPressed: _askPage, child: Text('${page + 1} / ${widget.pageCount}')),
        IconButton(
          tooltip: 'Next page',
          icon: const Icon(Icons.chevron_right),
          onPressed: current < last ? widget.controller.nextPage : null,
        ),
      ],
    );
  }
}

/// Pops with the zero-based page, or with null when the user cancels.
class GoToPageDialog extends StatefulWidget {
  const new({super.key, required this.pageCount});

  final int pageCount;

  @override
  State<GoToPageDialog> createState() => _GoToPageDialogState();
}

class _GoToPageDialogState extends State<GoToPageDialog> {
  final TextEditingController _number = TextEditingController();
  bool _isInvalid = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _submit() {
    final int? number = int.tryParse(_number.text);
    if (number == null || number < 1 || number > widget.pageCount) {
      setState(() => _isInvalid = true);
      return;
    }
    Navigator.pop(context, number - 1);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Go to page'),
    content: TextField(
      controller: _number,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        hintText: '1 - ${widget.pageCount}',
        errorText: _isInvalid ? 'Enter a page from 1 to ${widget.pageCount}' : null,
      ),
      onSubmitted: (String _) => _submit(),
    ),
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Go')),
    ],
  );
}
