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
    this.onLoaded,
    this.onError,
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
    this.onLoaded,
    this.onError,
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
    this.onLoaded,
    this.onError,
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
    this.onLoaded,
    this.onError,
  }) : _source = bytes,
       _isAsset = false,
       headers = const <String, String>{},
       timeout = Duration.zero,
       maxBytes = 0,
       bundle = null;

  /// A [Uri], a file path or asset name, or a [Uint8List].
  final Object _source;
  final bool _isAsset;

  /// HTTP headers of the download. Used by [PdfLoader.url] only.
  final Map<String, String> headers;

  /// Longest wait for the server to answer or to send more. Defaults to 30 seconds. Used by [PdfLoader.url] only.
  final Duration timeout;

  /// Largest download. Defaults to 200 MB. Used by [PdfLoader.url] only.
  final int maxBytes;

  /// Where the asset is read from. Defaults to `rootBundle`. Used by [PdfLoader.asset] only.
  final AssetBundle? bundle;

  /// Password of a protected PDF. Without it, or with a wrong one, the opening fails with a `PdfPasswordException`.
  final String? password;

  /// Keeps text layers, highlights and bookmarks between launches. Defaults to [NoPdfCache], which keeps nothing.
  final PdfCache cache;

  /// Name of the document in [cache]. See [PdfDocument.openUrl] and the others for the default.
  final String? cacheKey;

  /// Builds the view of the open document. Defaults to a [PdfView] with its default options.
  final PdfDocumentWidgetBuilder? builder;

  /// Defaults to a centered progress indicator.
  final WidgetBuilder? loadingBuilder;

  /// Defaults to an icon with a retry button, which needs a `MaterialApp` of `package:material_ui`: always pass a
  /// builder in an app that uses `package:flutter/material.dart`.
  ///
  /// The error is usually a `PdfException`, but can be any object. For a `PdfPasswordException` ask the user and
  /// rebuild the loader with [password]; `retry` alone repeats the same attempt.
  final PdfErrorWidgetBuilder? errorBuilder;

  /// Called once for every document that opened, also after a retry. It runs after the frame that builds the view, so a
  /// controller given to a [PdfView] in [builder] can navigate here. To start on another page, `PdfView.initialPage` is
  /// better: the first page does not show up before.
  ///
  /// The loader still owns the document: do not dispose it.
  final ValueChanged<PdfDocument>? onLoaded;

  /// Called once for every opening that failed, usually with a `PdfException`. [errorBuilder] shows the failure to the
  /// user. The error can contain a file path or an address, so do not log it unchecked.
  final void Function(Object error, StackTrace stackTrace)? onError;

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
    final PdfDocument document;
    try {
      document = await widget._open();
    } on Object catch (error, stack) {
      if (mounted && opening == _opening) {
        setState(() => _error = error);
        widget.onError?.call(error, stack);
      }
      return;
    }
    if (!mounted || opening != _opening) {
      document.dispose();
      return;
    }
    setState(() => _document = document);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The build could have replaced the document or removed the loader.
      if (mounted && identical(document, _document)) {
        widget.onLoaded?.call(document);
      }
    });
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
