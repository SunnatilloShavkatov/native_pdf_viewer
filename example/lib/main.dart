import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:path_provider/path_provider.dart';

void main() => runApp(const PdfViewerExampleApp());

/// The bundled documents.
enum DemoFile {
  guide('assets/guide.pdf', 'Guide (bookmarks, links)'),
  sample('assets/sample.pdf', 'Sample'),

  /// The password of this demo file is `demo`.
  protected('assets/protected.pdf', 'Protected (password: demo)');

  new(this.asset, this.label);

  final String asset;
  final String label;
}

class PdfViewerExampleApp extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pdf Viewer',
    theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
    home: const PdfDemoPage(),
  );
}

class PdfDemoPage extends StatefulWidget {
  const new({super.key});

  @override
  State<PdfDemoPage> createState() => _PdfDemoPageState();
}

class _PdfDemoPageState extends State<PdfDemoPage> {
  final PdfViewController _controller = PdfViewController();
  final TextEditingController _query = TextEditingController();
  PdfDocument? _document;
  List<PdfOutlineItem> _outline = const <PdfOutlineItem>[];
  String? _error;
  bool _searching = false;
  PdfLayoutMode _layoutMode = PdfLayoutMode.continuous;
  Axis _direction = Axis.vertical;

  @override
  void initState() {
    super.initState();
    unawaited(_open(DemoFile.guide));
  }

  @override
  void dispose() {
    _document?.dispose();
    _controller.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _open(DemoFile file) async {
    try {
      final Directory dir = await getApplicationDocumentsDirectory();
      final HivePdfCache cache = await HivePdfCache.open(path: dir.path);
      final PdfDocument? document = await _openWithPassword(file, cache);
      if (document == null) {
        return;
      }
      final List<PdfOutlineItem> outline = await document.outline();
      if (!mounted) {
        document.dispose();
        return;
      }
      final PdfDocument? previous = _document;
      setState(() {
        _document = document;
        _outline = outline;
        _error = null;
        _searching = false;
      });
      previous?.dispose();
    } on PdfException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    }
  }

  /// Asks for a password until the file opens. Returns null when the user gives up.
  Future<PdfDocument?> _openWithPassword(DemoFile file, PdfCache cache) async {
    String? password;
    while (true) {
      try {
        return await PdfDocument.openAsset(file.asset, password: password, cache: cache);
      } on PdfPasswordException catch (e) {
        if (!mounted) {
          return null;
        }
        password = await showDialog<String>(
          context: context,
          builder: (BuildContext context) => _PasswordDialog(isWrong: e.isWrongPassword),
        );
        if (password == null) {
          return null;
        }
      }
    }
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching) {
      _query.clear();
      _controller.searcher.clear();
    }
  }

  /// A link comes from the file, so show where it goes. A real app would open it after the user agrees.
  void _onLinkTap(Uri uri) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Link: $uri')));
  }

  @override
  Widget build(BuildContext context) {
    final PdfDocument? document = _document;
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Search', border: InputBorder.none),
                onSubmitted: (String query) => unawaited(_controller.searcher.search(query)),
              )
            : ListenableBuilder(
                listenable: _controller,
                builder: (BuildContext context, Widget? child) =>
                    Text('${_controller.currentPage + 1} / ${_controller.pageCount}'),
              ),
        actions: <Widget>[
          if (_searching) _SearchControls(searcher: _controller.searcher),
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: document == null ? null : _toggleSearch,
          ),
          if (!_searching) _menu(),
        ],
      ),
      drawer: _outline.isEmpty ? null : _OutlineDrawer(items: _outline, onTap: _controller.goTo),
      body: switch ((document, _error)) {
        (_, final String error) => Center(child: Text(error)),
        (final PdfDocument doc, _) => PdfView(
          document: doc,
          controller: _controller,
          layoutMode: _layoutMode,
          scrollDirection: _direction,
          onLinkTap: _onLinkTap,
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _menu() => PopupMenuButton<VoidCallback>(
    onSelected: (VoidCallback action) => action(),
    itemBuilder: (BuildContext context) => <PopupMenuEntry<VoidCallback>>[
      PopupMenuItem<VoidCallback>(
        value: () => _controller.setZoom(_controller.zoom + 0.5),
        child: const Text('Zoom in'),
      ),
      PopupMenuItem<VoidCallback>(
        value: () => _controller.setZoom(_controller.zoom - 0.5),
        child: const Text('Zoom out'),
      ),
      CheckedPopupMenuItem<VoidCallback>(
        checked: _layoutMode == PdfLayoutMode.single,
        value: () => setState(
          () => _layoutMode = _layoutMode == PdfLayoutMode.single ? PdfLayoutMode.continuous : PdfLayoutMode.single,
        ),
        child: const Text('Single page'),
      ),
      CheckedPopupMenuItem<VoidCallback>(
        checked: _direction == Axis.horizontal,
        value: () => setState(() => _direction = flipAxis(_direction)),
        child: const Text('Horizontal'),
      ),
      const PopupMenuDivider(),
      for (final DemoFile file in DemoFile.values)
        PopupMenuItem<VoidCallback>(value: () => unawaited(_open(file)), child: Text(file.label)),
    ],
  );
}

/// Match counter with previous and next buttons.
class _SearchControls extends StatelessWidget {
  const new({required this.searcher});

  final PdfTextSearcher searcher;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: searcher,
    builder: (BuildContext context, Widget? child) => Row(
      children: <Widget>[
        if (searcher.query.isNotEmpty) Text('${searcher.currentIndex + 1} / ${searcher.matchCount}'),
        IconButton(
          tooltip: 'Previous match',
          icon: const Icon(Icons.keyboard_arrow_up),
          onPressed: searcher.matchCount == 0 ? null : searcher.previous,
        ),
        IconButton(
          tooltip: 'Next match',
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: searcher.matchCount == 0 ? null : searcher.next,
        ),
      ],
    ),
  );
}

class _OutlineDrawer extends StatelessWidget {
  const new({required this.items, required this.onTap});

  final List<PdfOutlineItem> items;
  final ValueChanged<PdfDestination> onTap;

  @override
  Widget build(BuildContext context) => Drawer(
    child: SafeArea(child: ListView(children: _tiles(context, items, 0))),
  );

  List<Widget> _tiles(BuildContext context, List<PdfOutlineItem> items, int depth) => <Widget>[
    for (final PdfOutlineItem item in items) ...<Widget>[
      ListTile(
        contentPadding: EdgeInsets.only(left: 16 + depth * 16, right: 16),
        title: Text(item.title),
        enabled: item.destination != null,
        onTap: () {
          Navigator.pop(context);
          onTap(item.destination!);
        },
      ),
      ..._tiles(context, item.children, depth + 1),
    ],
  ];
}

class _PasswordDialog extends StatefulWidget {
  const new({required this.isWrong});

  final bool isWrong;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final TextEditingController _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _password.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Password'),
    content: TextField(
      controller: _password,
      autofocus: true,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(errorText: widget.isWrong ? 'Wrong password' : null),
      onSubmitted: (String _) => _submit(),
    ),
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Open')),
    ],
  );
}
