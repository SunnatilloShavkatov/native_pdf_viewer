import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';
import 'package:native_pdf_viewer/src/native/pdf_native.dart';

import 'support/fake_pdf_native.dart';

class _MemoryCache extends NoPdfCache implements PdfBookmarkCache {
  new(this.pages, {this.fails = false});

  List<int> pages;
  final bool fails;
  int calls = 0;

  @override
  Future<List<int>> readBookmarks(String documentKey) async {
    calls++;
    return fails ? throw StateError('read') : pages;
  }

  @override
  Future<void> writeBookmarks(String documentKey, List<int> pages) async {
    calls++;
    this.pages = fails ? throw StateError('write') : pages;
  }
}

Future<PdfDocument> _open(PdfCache cache, {String? password}) =>
    PdfDocument.openBytes(Uint8List(1), cache: cache, password: password);

void main() {
  setUp(() => PdfNative.instance = const FakePdfNative(pages: 10));

  test('bookmarks are toggled, sorted, announced and saved', () async {
    final _MemoryCache cache = _MemoryCache(<int>[]);
    final PdfDocument document = await _open(cache);
    int changes = 0;
    document.addListener(() => changes++);
    await document.toggleBookmark(7);
    await document.toggleBookmark(2);
    expect(document.bookmarkedPages, <int>[2, 7]);
    expect(document.isBookmarked(7), isTrue);
    expect((await _open(cache)).bookmarkedPages, <int>[2, 7]);
    await document.toggleBookmark(7);
    expect(document.isBookmarked(7), isFalse);
    expect(cache.pages, <int>[2]);
    expect(changes, 3);
    await expectLater(document.toggleBookmark(10), throwsRangeError);
  });

  test('saved bookmarks outside the document are ignored', () async {
    expect((await _open(_MemoryCache(<int>[-1, 3, 10]))).bookmarkedPages, <int>[3]);
  });

  test('bookmarks work in memory without a bookmark cache', () async {
    final PdfDocument document = await _open(const NoPdfCache());
    await document.toggleBookmark(1);
    expect(document.bookmarkedPages, <int>[1]);
  });

  test('a protected document never touches the cache', () async {
    PdfNative.instance = const FakePdfNative(pages: 10, password: 'test-pass');
    final _MemoryCache cache = _MemoryCache(<int>[1]);
    final PdfDocument document = await _open(cache, password: 'test-pass');
    await document.toggleBookmark(2);
    expect(document.bookmarkedPages, <int>[2]);
    expect(cache.calls, 0);
  });

  test('a failing cache is reported and bookmarks keep working', () async {
    final List<FlutterErrorDetails> reported = <FlutterErrorDetails>[];
    final FlutterExceptionHandler? previous = FlutterError.onError;
    FlutterError.onError = reported.add;
    addTearDown(() => FlutterError.onError = previous);
    final PdfDocument document = await _open(_MemoryCache(<int>[], fails: true));
    await document.toggleBookmark(4);
    expect(document.bookmarkedPages, <int>[4]);
    expect(reported, hasLength(2));
  });

  test('damaged bookmarks do not stop the document from opening', () async {
    final List<FlutterErrorDetails> reported = <FlutterErrorDetails>[];
    final FlutterExceptionHandler? previous = FlutterError.onError;
    FlutterError.onError = reported.add;
    addTearDown(() => FlutterError.onError = previous);
    final PdfDocument document = await _open(_MemoryCache(<dynamic>[1.5, 'a'].cast<int>()));
    expect(document.bookmarkedPages, isEmpty);
    expect(reported, hasLength(1));
  });

  test('HivePdfCache keeps bookmarks', () async {
    final Directory dir = await Directory.systemTemp.createTemp('pdf_bookmark_test');
    addTearDown(() => dir.delete(recursive: true));
    final HivePdfCache cache = await HivePdfCache.open(path: dir.path);
    expect(await cache.readBookmarks('doc'), isEmpty);
    await cache.writeBookmarks('doc', <int>[1, 5]);
    expect(await cache.readBookmarks('doc'), <int>[1, 5]);
    await cache.writeBookmarks('doc', <int>[]);
    expect(await cache.readBookmarks('doc'), isEmpty);
  });
}
