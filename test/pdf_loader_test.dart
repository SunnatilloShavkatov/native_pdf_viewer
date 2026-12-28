import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

/// Answers each opening by hand and records the closed documents.
class _ManualNative extends FakePdfNative {
  final List<Completer<int>> openings = <Completer<int>>[];
  final List<String?> passwords = <String?>[];
  final List<int> closed = <int>[];

  @override
  Future<int> openFile(String path, {String? password}) => _next(password);

  @override
  Future<int> openBytes(Uint8List bytes, {String? password}) => _next(password);

  Future<int> _next(String? password) {
    passwords.add(password);
    openings.add(Completer<int>());
    return openings.last.future;
  }

  @override
  void close(int docId) => closed.add(docId);
}

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(MaterialApp(home: child));

/// Lets the opening finish and the scroll head fade out, so no timer is left.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  late _ManualNative native;

  setUp(() => PdfNative.instance = native = _ManualNative());

  testWidgets('shows progress, then the document, and closes it', (WidgetTester tester) async {
    await _pump(tester, const PdfLoader.file('/a.pdf'));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(PdfView), findsNothing);

    native.openings.single.complete(1);
    await _settle(tester);
    expect(find.byType(PdfView), findsOneWidget);
    expect(native.closed, isEmpty);

    await _pump(tester, const SizedBox());
    expect(native.closed, <int>[1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closes a document that opens after the loader is gone', (WidgetTester tester) async {
    await _pump(tester, const PdfLoader.file('/a.pdf'));
    await _pump(tester, const SizedBox());
    native.openings.single.complete(1);
    await tester.pump();
    expect(native.closed, <int>[1]);
  });

  testWidgets('ignores a failure after the loader is gone', (WidgetTester tester) async {
    await _pump(tester, const PdfLoader.file('/a.pdf'));
    await _pump(tester, const SizedBox());
    native.openings.single.completeError(const PdfException('damaged'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an error and opens again on retry', (WidgetTester tester) async {
    await _pump(tester, const PdfLoader.file('/a.pdf'));
    native.openings.single.completeError(const PdfException('damaged'));
    await tester.pump();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    native.openings.last.complete(2);
    await _settle(tester);
    expect(native.openings, hasLength(2));
    expect(find.byType(PdfView), findsOneWidget);
  });

  testWidgets('uses the builders and ignores a repeated retry', (WidgetTester tester) async {
    late VoidCallback retry;
    await _pump(
      tester,
      PdfLoader.file(
        '/a.pdf',
        loadingBuilder: (_) => const Text('loading'),
        errorBuilder: (_, Object error, VoidCallback onRetry) {
          retry = onRetry;
          return Text((error as PdfException).message);
        },
        builder: (_, PdfDocument document) => Text('${document.pageCount} pages'),
      ),
    );
    expect(find.text('loading'), findsOneWidget);

    native.openings.single.completeError(const PdfException('damaged'));
    await tester.pump();
    expect(find.text('damaged'), findsOneWidget);

    retry();
    retry();
    expect(native.openings, hasLength(2));
    native.openings.last.complete(2);
    await tester.pump();
    expect(find.text('2 pages'), findsOneWidget);
  });

  testWidgets('another source replaces the document and drops the outdated opening', (WidgetTester tester) async {
    await _pump(tester, const PdfLoader.file('/a.pdf'));
    native.openings[0].complete(1);
    await _settle(tester);

    await _pump(tester, const PdfLoader.file('/b.pdf'));
    expect(native.closed, <int>[1]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await _pump(tester, const PdfLoader.file('/c.pdf'));
    native.openings[2].complete(3);
    await _settle(tester);
    native.openings[1].complete(2);
    await tester.pump();
    expect(native.closed, <int>[1, 2]);
    expect(find.byType(PdfView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rebuild keeps the document, a password opens it again', (WidgetTester tester) async {
    await _pump(tester, const PdfLoader.file('/a.pdf'));
    native.openings.single.completeError(const PdfPasswordException('locked', isWrongPassword: false));
    await tester.pump();

    await _pump(tester, PdfLoader.file('/a.pdf', loadingBuilder: (_) => const SizedBox()));
    expect(native.openings, hasLength(1));

    await _pump(tester, const PdfLoader.file('/a.pdf', password: 'test'));
    expect(native.passwords, <String?>[null, 'test']);
    native.openings.last.complete(2);
    await _settle(tester);
    expect(find.byType(PdfView), findsOneWidget);
  });

  testWidgets('reports every opening once, also after a retry', (WidgetTester tester) async {
    final List<PdfDocument> loaded = <PdfDocument>[];
    final List<Object> errors = <Object>[];
    late VoidCallback retry;
    PdfLoader loader() => PdfLoader.file(
      '/a.pdf',
      builder: (_, _) => const Text('open'),
      errorBuilder: (_, _, VoidCallback again) {
        retry = again;
        return const Text('failed');
      },
      onLoaded: loaded.add,
      onError: (Object error, StackTrace _) => errors.add(error),
    );
    await _pump(tester, loader());
    native.openings.single.completeError(const PdfException('damaged'));
    await tester.pump();
    expect(errors, <Object>[isA<PdfException>()]);
    expect(loaded, isEmpty);

    retry();
    native.openings.last.complete(2);
    await tester.pump();
    await _pump(tester, loader());
    expect(loaded.single.pageCount, 2);
    expect(errors, hasLength(1));
  });

  testWidgets('does not report an outdated opening', (WidgetTester tester) async {
    int calls = 0;
    await _pump(tester, PdfLoader.file('/a.pdf', onLoaded: (_) => calls++, onError: (_, _) => calls++));
    await tester.pumpWidget(const SizedBox());
    native.openings.single.complete(1);
    await tester.pump();
    expect(calls, 0);
    expect(native.closed, <int>[1]);
  });

  testWidgets('the controller can navigate in onLoaded', (WidgetTester tester) async {
    final PdfViewController controller = PdfViewController();
    addTearDown(controller.dispose);
    await _pump(
      tester,
      PdfLoader.file(
        '/a.pdf',
        builder: (_, PdfDocument document) => PdfView(document: document, controller: controller),
        onLoaded: (_) => controller.jumpToPage(1),
      ),
    );
    native.openings.single.complete(1);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(controller.currentPage, 1);
  });

  testWidgets('an error thrown by onLoaded is not shown as a failed opening', (WidgetTester tester) async {
    await _pump(
      tester,
      PdfLoader.file('/a.pdf', builder: (_, _) => const Text('open'), onLoaded: (_) => throw StateError('app')),
    );
    native.openings.single.complete(1);
    await tester.pump();
    expect(tester.takeException(), isStateError);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('opens bytes', (WidgetTester tester) async {
    await _pump(tester, PdfLoader.bytes(Uint8List(1), builder: (_, _) => const Text('open')));
    native.openings.single.complete(1);
    await tester.pump();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('passes the reason of a bad address and a missing asset on', (WidgetTester tester) async {
    Object? failure;
    Widget onError(BuildContext context, Object error, VoidCallback retry) {
      failure = error;
      return const Text('failed');
    }

    await _pump(tester, PdfLoader.url(Uri.parse('file:///a.pdf'), errorBuilder: onError));
    await tester.pump();
    expect(failure, isA<PdfException>());

    failure = null;
    await _pump(tester, PdfLoader.asset('missing.pdf', errorBuilder: onError));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(failure, isNotNull);
    expect(native.openings, isEmpty);
  });
}
