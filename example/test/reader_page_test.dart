import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer_example/reader_bottom_bar.dart';
import 'package:native_pdf_viewer_example/reader_page.dart';
import 'package:native_pdf_viewer_example/reader_sheets.dart';
import 'package:native_pdf_viewer_example/reader_theme.dart';
import 'package:native_pdf_viewer_example/reading_store.dart';

import '../../test/support/fake_pdf_native.dart';

const String _outline =
    '[{"title":"One","page":0,"y":0,"children":[]},'
    '{"title":"Two","page":4,"y":0,"children":[{"title":"Two and a half","page":6,"y":0,"children":[]}]}]';

const Offset _left = Offset(10, 300);
const Offset _center = Offset(200, 300);
const Offset _right = Offset(390, 300);

void main() {
  late Directory dir;
  late ReadingStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('reader_page');
    store = ReadingStore.load(File('${dir.path}/reading.json'));
  });
  tearDown(() {
    store.dispose();
    dir.deleteSync(recursive: true);
  });

  int? page() => store.progressOf('book')?.page;

  /// Lets animations and tap timers finish. `pumpAndSettle` would wait forever for a loading page.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    String links = '[]',
    Size size = const Size(400, 600),
    int pages = 10,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PdfNative.instance = FakePdfNative(pages: pages, outlineJson: _outline, linksJson: links, image: onePixelImage);
    final PdfDocument document = await PdfDocument.openBytes(Uint8List(1));
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderPage(bookId: 'book', title: 'Book', document: document, store: store),
      ),
    );
    await settle(tester);
  }

  bool barsVisible(WidgetTester tester) => tester.getRect(find.byType(ReaderBottomBar)).top < 600;

  testWidgets('continues from the last page', (WidgetTester tester) async {
    store.saveProgress('book', const BookProgress(page: 5, pageCount: 10));
    await open(tester);
    expect(find.text('6 / 10').hitTestable(), findsOneWidget);
    expect(find.text('Two'), findsOneWidget, reason: 'the current chapter');
  });

  testWidgets('a tap at an edge turns the page, fast taps turn several', (WidgetTester tester) async {
    await open(tester);
    await tester.tapAt(_right);
    await settle(tester);
    expect(page(), 1);
    await tester.tapAt(_right);
    // The first frame only starts the animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(_right);
    await settle(tester);
    expect(page(), 3);
    await tester.tapAt(_left);
    await settle(tester);
    expect(page(), 2);
    expect(barsVisible(tester), isTrue);
  });

  testWidgets('a tap in the middle hides and shows the bars, a double tap zooms', (WidgetTester tester) async {
    await open(tester);
    expect(barsVisible(tester), isTrue);
    await tester.tapAt(_center);
    await settle(tester);
    expect(barsVisible(tester), isFalse);

    await tester.tapAt(_center);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(_center);
    await settle(tester);
    expect(barsVisible(tester), isFalse);
    // Zoomed in, a tap at the edge must not lose the place.
    await tester.tapAt(_right);
    await settle(tester);
    expect(page(), isNull);
    expect(barsVisible(tester), isTrue);
  });

  testWidgets('a swipe turns the page and leaves the bars', (WidgetTester tester) async {
    await open(tester);
    await tester.flingFrom(_center, const Offset(-150, 0), 1000);
    await settle(tester);
    expect(page(), 1);
    expect(barsVisible(tester), isTrue);
  });

  testWidgets('a web link shows its address and leaves the bars', (WidgetTester tester) async {
    await open(tester, links: '[[0,0,1,1,"https://example.com/",-1,0]]');
    await tester.tapAt(_center);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Link: https://example.com/'), findsOneWidget);
    expect(barsVisible(tester), isTrue);
    await settle(tester);
  });

  testWidgets('goes to a typed page and refuses a wrong one', (WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.text('1 / 10').hitTestable());
    await settle(tester);
    await tester.enterText(find.byType(TextField), '11');
    await tester.tap(find.text('Go'));
    await settle(tester);
    expect(find.byType(GoToPageDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), '8');
    await tester.tap(find.text('Go'));
    await settle(tester);
    expect(page(), 7);
  });

  testWidgets('the slider moves through the book', (WidgetTester tester) async {
    await open(tester);
    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await settle(tester);
    expect(page(), 9);
  });

  testWidgets('the contents open a chapter', (WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Contents'));
    await settle(tester);
    await tester.tap(find.text('Two and a half'));
    await settle(tester);
    expect(page(), 6);
  });

  testWidgets('a bookmark is added and leads back to its page', (WidgetTester tester) async {
    store.saveProgress('book', const BookProgress(page: 5, pageCount: 10));
    await open(tester);
    await tester.tap(find.byTooltip('Bookmark this page'));
    await tester.pump();
    expect(find.byTooltip('Remove bookmark'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous page'));
    await settle(tester);
    expect(find.byTooltip('Bookmark this page'), findsOneWidget);
    await tester.tap(find.byTooltip('Contents'));
    await settle(tester);
    await tester.tap(find.text('Page 6'));
    await settle(tester);
    expect(page(), 5);
    await tester.tap(find.byTooltip('Remove bookmark'));
    await tester.pump();
    expect(find.byTooltip('Bookmark this page'), findsOneWidget);
  });

  testWidgets('two pages in landscape share the bookmark button, and the end is reached', (WidgetTester tester) async {
    store.saveProgress('book', const BookProgress(page: 2, pageCount: 11));
    await open(tester, size: const Size(900, 500), pages: 11);
    await tester.tap(find.byTooltip('Bookmark this page'));
    await tester.tap(find.byTooltip('Previous page'));
    await settle(tester);
    expect(find.byTooltip('Bookmark this page'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await settle(tester);
    expect(page(), 1, reason: 'the bookmarked page is on the right');
    await tester.tap(find.byTooltip('Remove bookmark'));
    await tester.pump();
    expect(find.byTooltip('Bookmark this page'), findsOneWidget);
    for (int i = 0; i < 4; i++) {
      await tester.tap(find.byTooltip('Next page'));
      await settle(tester);
    }
    expect(store.progressOf('book')?.fraction, 1);
    expect(find.text('11 / 11').hitTestable(), findsOneWidget);
  });

  testWidgets('a new theme or arrangement keeps the page', (WidgetTester tester) async {
    store.saveProgress('book', const BookProgress(page: 5, pageCount: 10));
    await open(tester);
    await tester.tap(find.byTooltip('Display'));
    await settle(tester);
    await tester.tap(find.text('Night'));
    await tester.tap(find.text('Scroll'));
    await settle(tester);
    expect(store.theme, ReaderTheme.night);
    final Material sheet = tester.widget(
      find.descendant(of: find.byType(DisplaySheet), matching: find.byType(Material)).first,
    );
    expect(sheet.color, ReaderTheme.night.themeData.colorScheme.surfaceContainerLow, reason: 'recolored while open');
    expect(store.layout, PdfLayoutMode.continuous);
    Navigator.pop(tester.element(find.byType(DisplaySheet)));
    await settle(tester);
    expect(find.text('6 / 10').hitTestable(), findsOneWidget);
    await tester.tapAt(_right);
    await settle(tester);
    expect(page(), 5, reason: 'edges do not turn pages while they scroll');
  });

  testWidgets('back closes the search first', (WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Search'));
    await settle(tester);
    expect(find.byType(TextField), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ReaderPage), findsOneWidget);
  });
}
