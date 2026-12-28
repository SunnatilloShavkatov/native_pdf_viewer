import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';
import 'package:native_pdf_viewer/src/widgets/pdf_page_view.dart';

import 'support/fake_pdf_native.dart';

/// "cat" in the upper part of every page, and a web link in the middle.
const String _layer = '[["c",0.1,0.3,0.2,0.35],["a",0.2,0.3,0.3,0.35],["t",0.3,0.3,0.4,0.35]]';
const String _links = '[[0.4,0.45,0.6,0.55,"https://example.com/",-1,0]]';

final TargetPlatformVariant _macOS = TargetPlatformVariant.only(TargetPlatform.macOS);
final TargetPlatformVariant _linux = TargetPlatformVariant.only(TargetPlatform.linux);
final TargetPlatformVariant _android = TargetPlatformVariant.only(TargetPlatform.android);

void main() {
  late PdfViewController controller;

  setUp(() => controller = PdfViewController());
  tearDown(() => controller.dispose());

  /// Shows pages of 400 x 517.6 in a view of 400 x 580 at the top left corner of the window.
  Future<void> show(
    WidgetTester tester, {
    int pages = 5,
    bool enableTextSelection = true,
    PdfLayoutMode layoutMode = PdfLayoutMode.continuous,
    Widget? below,
  }) async {
    PdfNative.instance = FakePdfNative(pages: pages, image: onePixelImage, layerJson: _layer, linksJson: _links);
    final PdfDocument document = await PdfDocument.openBytes(Uint8List(1));
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 400,
                  height: 540,
                  child: PdfView(
                    document: document,
                    controller: controller,
                    layoutMode: layoutMode,
                    enableTextSelection: enableTextSelection,
                  ),
                ),
                ?below,
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Offset onPage(WidgetTester tester, double x, double y) {
    final Rect page = tester.getRect(find.byType(PdfPageView).first);
    return Offset(page.left + x * page.width, page.top + y * page.height);
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset to, {PointerDeviceKind kind = .mouse}) async {
    final TestGesture gesture = await tester.startGesture(from, kind: kind);
    for (int i = 1; i <= 5; i++) {
      await gesture.moveTo(Offset.lerp(from, to, i / 5)!);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
  }

  double listOffset(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).at(1)).position.pixels;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, {LogicalKeyboardKey? modifier}) async {
    if (modifier != null) {
      await tester.sendKeyDownEvent(modifier);
    }
    await tester.sendKeyEvent(key);
    if (modifier != null) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pumpAndSettle();
  }

  group('mouse', () {
    testWidgets('a drag selects the glyphs between press and release', (WidgetTester tester) async {
      await show(tester);
      await drag(tester, onPage(tester, 0.22, 0.32), onPage(tester, 0.38, 0.32));
      expect(controller.selectedText, 'at');
      await drag(tester, onPage(tester, 0.28, 0.32), onPage(tester, 0.12, 0.32));
      expect(controller.selectedText, 'ca');
      expect(listOffset(tester), 0);
    });

    testWidgets('a drag from an empty place selects once it reaches text', (WidgetTester tester) async {
      await show(tester);
      await drag(tester, onPage(tester, 0.05, 0.1), onPage(tester, 0.05, 0.2));
      expect(controller.selection, isNull);
      await drag(tester, onPage(tester, 0.05, 0.1), onPage(tester, 0.25, 0.32));
      expect(controller.selectedText, 'ca');
      await drag(tester, onPage(tester, 0.8, 0.8), onPage(tester, 0.8, 0.9));
      expect(controller.selection, isNull);
    });

    testWidgets('holding the button before the drag does not select a word', (WidgetTester tester) async {
      await show(tester);
      final TestGesture gesture = await tester.startGesture(onPage(tester, 0.22, 0.32), kind: .mouse);
      await tester.pump(const Duration(seconds: 1));
      expect(controller.selection, isNull);
      await gesture.moveTo(onPage(tester, 0.28, 0.33));
      await tester.pump();
      expect(controller.selectedText, 'a');
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('selects nothing when selection is off', (WidgetTester tester) async {
      await show(tester, enableTextSelection: false);
      await drag(tester, onPage(tester, 0.22, 0.32), onPage(tester, 0.38, 0.32));
      expect(controller.selection, isNull);
    });

    testWidgets('a finger still scrolls and selects with a long press', (WidgetTester tester) async {
      await show(tester);
      await drag(tester, onPage(tester, 0.22, 0.32), onPage(tester, 0.22, 0.02), kind: .touch);
      expect(controller.selection, isNull);
      expect(listOffset(tester), greaterThan(50));
      await tester.longPressAt(onPage(tester, 0.22, 0.32));
      await tester.pump();
      expect(controller.selectedText, 'cat');
    });

    testWidgets('the cursor shows text, links and highlights', (WidgetTester tester) async {
      await show(tester);
      final TestGesture mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: const Offset(700, 500));
      addTearDown(mouse.removePointer);
      Future<MouseCursor?> cursorAt(Offset at) async {
        await mouse.moveTo(at);
        await tester.pump();
        await mouse.moveTo(at + const Offset(1, 0));
        await tester.pump();
        return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
      }

      expect(await cursorAt(onPage(tester, 0.25, 0.32)), SystemMouseCursors.text);
      expect(await cursorAt(onPage(tester, 0.5, 0.5)), SystemMouseCursors.click);
      expect(await cursorAt(onPage(tester, 0.8, 0.8)), SystemMouseCursors.basic);
      await tester.longPressAt(onPage(tester, 0.25, 0.32));
      await controller.highlightSelection();
      await tester.pump();
      expect(await cursorAt(onPage(tester, 0.25, 0.32)), SystemMouseCursors.click);
    }, variant: _macOS);
  });

  group('trackpad', () {
    testWidgets('a pinch zooms around the pointer', (WidgetTester tester) async {
      await show(tester);
      final Offset at = onPage(tester, 0.25, 0.32);
      final TestGesture gesture = await tester.createGesture(kind: .trackpad);
      await gesture.panZoomStart(at);
      await gesture.panZoomUpdate(at, scale: 1.1);
      await tester.pump();
      await gesture.panZoomUpdate(at, scale: 2.2);
      await tester.pump();
      expect(controller.zoom, closeTo(2, 0.01));
      expect(onPage(tester, 0.25, 0.32), offsetMoreOrLessEquals(at, epsilon: 1));
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      expect(controller.zoom, closeTo(2, 0.01));

      await gesture.panZoomStart(at);
      await gesture.panZoomUpdate(at, scale: 0.9);
      await gesture.panZoomUpdate(at, scale: 0.1);
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      expect(controller.zoom, 1);
    });

    testWidgets('two fingers scroll without zooming, also after a pinch', (WidgetTester tester) async {
      await show(tester);
      final Offset at = onPage(tester, 0.25, 0.32);
      final TestGesture gesture = await tester.createGesture(kind: .trackpad);
      Future<void> scroll() async {
        await gesture.panZoomStart(at);
        for (int i = 1; i <= 5; i++) {
          await gesture.panZoomUpdate(at, pan: Offset(0, -40.0 * i));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.panZoomEnd();
        await tester.pumpAndSettle();
      }

      await scroll();
      expect(controller.zoom, 1);
      final double first = listOffset(tester);
      expect(first, greaterThan(100));
      await gesture.panZoomStart(at);
      await gesture.panZoomUpdate(at, scale: 1.1);
      await gesture.panZoomUpdate(at, scale: 1.2);
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      final double pinched = listOffset(tester);
      await scroll();
      expect(listOffset(tester), greaterThan(pinched + 100));
    }, variant: _macOS);
  });

  group('wheel', () {
    Future<void> wheel(WidgetTester tester, Offset at, double dy, {LogicalKeyboardKey? modifier}) async {
      final TestPointer pointer = TestPointer(1, .mouse)..hover(at);
      if (modifier != null) {
        await tester.sendKeyDownEvent(modifier);
      }
      await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
      if (modifier != null) {
        await tester.sendKeyUpEvent(modifier);
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
    }

    testWidgets('scrolls without a modifier', (WidgetTester tester) async {
      await show(tester);
      await wheel(tester, onPage(tester, 0.25, 0.32), 100);
      expect(controller.zoom, 1);
      expect(listOffset(tester), 100);
    });

    for (final LogicalKeyboardKey modifier in <LogicalKeyboardKey>[
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.controlLeft,
    ]) {
      testWidgets('zooms around the pointer with ${modifier.debugName}', (WidgetTester tester) async {
        await show(tester);
        final Offset at = onPage(tester, 0.25, 0.5);
        await wheel(tester, at, -100, modifier: modifier);
        expect(controller.zoom, closeTo(1.65, 0.01));
        expect(onPage(tester, 0.25, 0.5), offsetMoreOrLessEquals(at, epsilon: 1));
        await wheel(tester, at, 1000, modifier: modifier);
        expect(controller.zoom, 1);
        await wheel(tester, at, -10000, modifier: modifier);
        expect(controller.zoom, 4);
      });
    }
  });

  group('keyboard', () {
    testWidgets('selects all, copies and clears', (WidgetTester tester) async {
      final List<Object?> copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map<Object?, Object?>)['text']);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await show(tester);
      await press(tester, LogicalKeyboardKey.keyA, modifier: LogicalKeyboardKey.metaLeft);
      expect(controller.selectedText, 'cat');
      await press(tester, LogicalKeyboardKey.keyC, modifier: LogicalKeyboardKey.metaLeft);
      expect(copied, <Object?>['cat']);
      await press(tester, LogicalKeyboardKey.escape);
      expect(controller.selection, isNull);
    }, variant: _macOS);

    testWidgets('select all does nothing when selection is off', (WidgetTester tester) async {
      await show(tester, enableTextSelection: false);
      await press(tester, LogicalKeyboardKey.keyA, modifier: LogicalKeyboardKey.metaLeft);
      expect(controller.selection, isNull);
    }, variant: _macOS);

    testWidgets('leaves keys without an effect to the app', (WidgetTester tester) async {
      await show(tester);
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyA), isFalse);
    }, variant: _macOS);

    testWidgets('zooms with cmd', (WidgetTester tester) async {
      await show(tester);
      await press(tester, LogicalKeyboardKey.equal, modifier: LogicalKeyboardKey.metaLeft);
      expect(controller.zoom, 1.25);
      await press(tester, LogicalKeyboardKey.equal, modifier: LogicalKeyboardKey.metaLeft);
      await press(tester, LogicalKeyboardKey.minus, modifier: LogicalKeyboardKey.metaLeft);
      expect(controller.zoom, 1.25);
      await press(tester, LogicalKeyboardKey.digit0, modifier: LogicalKeyboardKey.metaLeft);
      expect(controller.zoom, 1);
    }, variant: _macOS);

    testWidgets('zooms with ctrl elsewhere', (WidgetTester tester) async {
      await show(tester);
      await press(tester, LogicalKeyboardKey.equal, modifier: LogicalKeyboardKey.metaLeft);
      expect(controller.zoom, 1);
      await press(tester, LogicalKeyboardKey.equal, modifier: LogicalKeyboardKey.controlLeft);
      expect(controller.zoom, 1.25);
    }, variant: _linux);

    testWidgets('scrolls the list and turns pages sideways', (WidgetTester tester) async {
      await show(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(listOffset(tester), 50);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(listOffset(tester), 0);
      await press(tester, LogicalKeyboardKey.pageDown);
      expect(listOffset(tester), closeTo(540 * 0.9, 0.01));
      await press(tester, LogicalKeyboardKey.pageUp);
      expect(listOffset(tester), 0);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.currentPage, 1);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(controller.currentPage, 0);
    }, variant: _macOS);

    testWidgets('scrolls a zoomed list sideways', (WidgetTester tester) async {
      await show(tester);
      controller.setZoom(2);
      await tester.pumpAndSettle();
      final double left = onPage(tester, 0, 0).dx;
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(onPage(tester, 0, 0).dx, closeTo(left - 50, 0.01));
      expect(controller.currentPage, 0);
    }, variant: _macOS);

    testWidgets('turns single pages, and scrolls a zoomed one first', (WidgetTester tester) async {
      await show(tester, layoutMode: PdfLayoutMode.single);
      await press(tester, LogicalKeyboardKey.pageDown);
      expect(controller.currentPage, 1);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.currentPage, 2);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(controller.currentPage, 1);
      controller.setZoom(2);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.pageDown);
      expect(controller.currentPage, 1);
      await press(tester, LogicalKeyboardKey.pageDown);
      await press(tester, LogicalKeyboardKey.pageDown);
      expect(controller.currentPage, 2);
    }, variant: _macOS);

    testWidgets('a finger leaves the focus in a text field, a click takes it', (WidgetTester tester) async {
      final FocusNode field = FocusNode();
      addTearDown(field.dispose);
      await show(
        tester,
        below: SizedBox(width: 200, child: TextField(focusNode: field)),
      );
      expect(field.hasFocus, isFalse);
      field.requestFocus();
      await tester.pump();
      await tester.tapAt(onPage(tester, 0.8, 0.8));
      await tester.pump(const Duration(milliseconds: 400));
      expect(field.hasFocus, isTrue);
      await tester.tapAt(onPage(tester, 0.8, 0.8), kind: .mouse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(field.hasFocus, isFalse);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(listOffset(tester), 50);
    }, variant: _android);

    testWidgets('does not take the focus on a phone by itself', (WidgetTester tester) async {
      await show(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(listOffset(tester), 0);
    }, variant: _android);
  });
}
