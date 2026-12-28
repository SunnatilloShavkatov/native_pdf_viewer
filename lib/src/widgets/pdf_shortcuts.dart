import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// What a key press asks a `PdfView` to do.
enum PdfKeyAction {
  copy,
  selectAll,
  zoomIn,
  zoomOut,
  resetZoom,
  pageUp,
  pageDown,
  scrollUp,
  scrollDown,
  scrollLeft,
  scrollRight,
  clearSelection,
}

const Map<SingleActivator, PdfKeyAction> _plainKeys = <SingleActivator, PdfKeyAction>{
  SingleActivator(LogicalKeyboardKey.pageUp): PdfKeyAction.pageUp,
  SingleActivator(LogicalKeyboardKey.pageDown): PdfKeyAction.pageDown,
  SingleActivator(LogicalKeyboardKey.arrowUp): PdfKeyAction.scrollUp,
  SingleActivator(LogicalKeyboardKey.arrowDown): PdfKeyAction.scrollDown,
  SingleActivator(LogicalKeyboardKey.arrowLeft): PdfKeyAction.scrollLeft,
  SingleActivator(LogicalKeyboardKey.arrowRight): PdfKeyAction.scrollRight,
  SingleActivator(LogicalKeyboardKey.escape): PdfKeyAction.clearSelection,
};

Map<SingleActivator, PdfKeyAction> _commandKeys({required bool meta}) {
  SingleActivator key(LogicalKeyboardKey trigger, {bool shift = false}) =>
      SingleActivator(trigger, meta: meta, control: !meta, shift: shift);
  return <SingleActivator, PdfKeyAction>{
    key(LogicalKeyboardKey.keyC): PdfKeyAction.copy,
    key(LogicalKeyboardKey.keyA): PdfKeyAction.selectAll,
    // "+" needs shift on many keyboards, where the key arrives as either of the two.
    key(LogicalKeyboardKey.equal): PdfKeyAction.zoomIn,
    key(LogicalKeyboardKey.equal, shift: true): PdfKeyAction.zoomIn,
    key(LogicalKeyboardKey.add): PdfKeyAction.zoomIn,
    key(LogicalKeyboardKey.add, shift: true): PdfKeyAction.zoomIn,
    key(LogicalKeyboardKey.numpadAdd): PdfKeyAction.zoomIn,
    key(LogicalKeyboardKey.minus): PdfKeyAction.zoomOut,
    key(LogicalKeyboardKey.numpadSubtract): PdfKeyAction.zoomOut,
    key(LogicalKeyboardKey.digit0): PdfKeyAction.resetZoom,
    key(LogicalKeyboardKey.numpad0): PdfKeyAction.resetZoom,
  };
}

final Map<SingleActivator, PdfKeyAction> _metaKeys = _commandKeys(meta: true);
final Map<SingleActivator, PdfKeyAction> _controlKeys = _commandKeys(meta: false);

/// The action of [event] with the keys that are held now, or null. Commands use cmd on Apple platforms, and ctrl
/// elsewhere.
PdfKeyAction? keyActionFor(KeyEvent event) {
  final bool isApple = defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;
  for (final Map<SingleActivator, PdfKeyAction> keys in <Map<SingleActivator, PdfKeyAction>>[
    _plainKeys,
    if (isApple) _metaKeys else _controlKeys,
  ]) {
    for (final MapEntry<SingleActivator, PdfKeyAction> entry in keys.entries) {
      if (entry.key.accepts(event, HardwareKeyboard.instance)) {
        return entry.value;
      }
    }
  }
  return null;
}

/// True on the platforms where a keyboard and a mouse are the normal input.
bool get isDesktopPlatform => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
  TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => false,
};
