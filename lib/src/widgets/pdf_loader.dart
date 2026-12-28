import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/src/cache/pdf_cache.dart';
import 'package:native_pdf_viewer/src/pdf_document.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_view.dart';

/// Builds the view of an open document, usually a [PdfView].
typedef PdfDocumentWidgetBuilder = Widget Function(BuildContext context, PdfDocument document);

/// Builds the view shown when a document did not open. Call `retry` to try again.
typedef PdfErrorWidgetBuilder = Widget Function(BuildContext context, Object error, VoidCallback retry);

/// Opens a PDF, shows it, and disposes it: a [PdfView] without the code around it.
///
/// ```dart
/// PdfLoader.url(Uri.parse('https://example.com/a.pdf'))
/// ```
///
/// The loader owns the document, so [builder] must not dispose it or keep it after the loader is gone.
///
/// Another source, [password] or [cacheKey] opens the document again. Other changes have an effect only on the next
/// opening. A file that changes under the same path is not noticed: give the loader a new [key] to open it again.
class PdfLoader extends StatefulWidget {
  /// See [PdfDocument.openUrl].
  const new url(
    Uri url, {
    super.key,
    this.headers = const <String, String>{},
    this.timeout = const Duration(seconds: 30),
    this.maxBytes = 200 * 1024 * 1024,
    this.password,
    this.cache = const NoPdfCache(),
    this.cacheKey,
    this.builder,
    this.loadingBuilder,
    this.errorBuilder,
  }) : _source = url,
       _isAsset = false,
       bundle = null;

  /// See [PdfDocument.openFile].
  const new file(
    String path, {
    super.key,
    this.password,
    this.cache = const NoPdfCache(),
    this.cacheKey,
    this.builder,
    this.loadingBuilder,
    this.errorBuilder,
  }) : _source = path,
       _isAsset = false,
       headers = const <String, String>{},
       timeout = Duration.zero,
       maxBytes = 0,
       bundle = null;

  /// See [PdfDocument.openAsset].
  const new asset(
    String assetName, {
    super.key,
    this.bundle,
    this.password,
    this.cache = const NoPdfCache(),
    this.cacheKey,
    this.builder,
    this.loadingBuilder,
    this.errorBuilder,
  }) : _source = assetName,
       _isAsset = true,
       headers = const <String, String>{},
       timeout = Duration.zero,
       maxBytes = 0;

  /// See [PdfDocument.openBytes]. Keep the same list between builds: another list opens the document again.
  const new bytes(
    Uint8List bytes, {
    super.key,
    this.password,
    this.cache = const NoPdfCache(),
    this.cacheKey,
    this.builder,
    this.loadingBuilder,
    this.errorBuilder,
  }) : _source = bytes,
       _isAsset = false,
       headers = const <String, String>{},
       timeout = Duration.zero,
       maxBytes = 0,
       bundle = null;

  /// A [Uri], a file path or asset name, or a [Uint8List].
  final Object _source;
  final bool _isAsset;

  /// Used by [PdfLoader.url] only.
  final Map<String, String> headers;
  final Duration timeout;
  final int maxBytes;

  /// Used by [PdfLoader.asset] only.
  final AssetBundle? bundle;

  final String? password;
  final PdfCache cache;
  final String? cacheKey;

  /// Defaults to a [PdfView] with its default options.
  final PdfDocumentWidgetBuilder? builder;

  /// Defaults to a centered progress indicator.
  final WidgetBuilder? loadingBuilder;

  /// Defaults to an icon with a retry button. Pass one to tell the user what went wrong, or to ask for a password on a
  /// `PdfPasswordException`.
  final PdfErrorWidgetBuilder? errorBuilder;

  Future<PdfDocument> _open() => switch (_source) {
    final Uri url => PdfDocument.openUrl(
      url,
      headers: headers,
      timeout: timeout,
      maxBytes: maxBytes,
      password: password,
      cache: cache,
      cacheKey: cacheKey,
    ),
    final Uint8List bytes => PdfDocument.openBytes(bytes, password: password, cache: cache, cacheKey: cacheKey),
    final String name when _isAsset => PdfDocument.openAsset(
      name,
      bundle: bundle,
      password: password,
      cache: cache,
      cacheKey: cacheKey,
    ),
    final Object path => PdfDocument.openFile(path as String, password: password, cache: cache, cacheKey: cacheKey),
  };

  bool _opensSameAs(PdfLoader other) =>
      _source == other._source &&
      _isAsset == other._isAsset &&
      password == other.password &&
      cacheKey == other.cacheKey;

  @override
  State<PdfLoader> createState() => _PdfLoaderState();
}

class _PdfLoaderState extends State<PdfLoader> {
  PdfDocument? _document;
  Object? _error;

  /// Counts the openings, so the result of an outdated one is dropped.
  int _opening = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void didUpdateWidget(PdfLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget._opensSameAs(oldWidget)) {
      _document?.dispose();
      _document = null;
      _error = null;
      unawaited(_open());
    }
  }

  @override
  void dispose() {
    _document?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final int opening = ++_opening;
    try {
      final PdfDocument document = await widget._open();
      if (!mounted || opening != _opening) {
        document.dispose();
        return;
      }
      setState(() => _document = document);
    } on Object catch (error) {
      if (mounted && opening == _opening) {
        setState(() => _error = error);
      }
    }
  }

  void _retry() {
    // A second tap, or a tap on a view kept by the app, must not open the document twice.
    if (!mounted || _error == null) {
      return;
    }
    setState(() => _error = null);
    unawaited(_open());
  }

  @override
  Widget build(BuildContext context) {
    final PdfDocument? document = _document;
    if (document != null) {
      return widget.builder?.call(context, document) ?? PdfView(document: document);
    }
    final Object? error = _error;
    if (error != null) {
      return widget.errorBuilder?.call(context, error, _retry) ?? _PdfLoadError(onRetry: _retry);
    }
    return widget.loadingBuilder?.call(context) ?? const Center(child: CircularProgressIndicator());
  }
}

class _PdfLoadError extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
        IconButton(
          // The only text here, taken from Flutter because it is already translated.
          tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
          icon: const Icon(Icons.refresh),
          onPressed: onRetry,
        ),
      ],
    ),
  );
}
