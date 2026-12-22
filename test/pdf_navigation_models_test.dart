import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/native_pdf_viewer.dart';

void main() {
  test('links keep web, mail and phone addresses and drop everything else', () {
    final List<PdfLink> links = PdfLink.listFromJson(
      '[[0,0,1,0.1,"https://example.com/a",-1,0],[0,0,1,0.1,"mailto:a@example.com",-1,0],'
      '[0,0,1,0.1,"tel:+998000000000",-1,0],[0,0,1,0.1,"javascript:alert(1)",-1,0],'
      '[0,0,1,0.1,"file:///etc/hosts",-1,0],[0,0,1,0.1,"intent://x#Intent;end",-1,0],'
      '[0,0,1,0.1,"JAVASCRIPT:alert(1)",-1,0],[0,0,1,0.1,"/relative",-1,0],[0,0,1,0.1,"http://[broken",-1,0]]',
    );
    expect(links.map((PdfLink link) => link.uri!.scheme), <String>['https', 'mailto', 'tel']);
  });

  test('an internal link has a destination', () {
    final PdfLink link = PdfLink.listFromJson('[[0.1,0.2,0.3,0.4,"",4,0.5]]').single;
    expect(link.rect, const Rect.fromLTRB(0.1, 0.2, 0.3, 0.4));
    expect(link.uri, isNull);
    expect(link.destination?.page, 4);
    expect(link.destination?.top, 0.5);
  });
}
