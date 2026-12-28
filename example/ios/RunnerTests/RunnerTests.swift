import Foundation
import Testing
import UIKit

@testable import native_pdf_viewer

/// Checks the Swift side without Dart. The Dart side is covered by `integration_test/native_test.dart`.
struct RunnerTests {
  private static let pageSize = CGSize(width: 200, height: 300)

  private static func makePdf(pages: Int) -> Data {
    UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize)).pdfData { context in
      for page in 0..<pages {
        context.beginPage()
        ("Page \(page)" as NSString).draw(at: CGPoint(x: 20, y: 20))
      }
    }
  }

  private static func open(_ data: Data) async -> Int32 {
    await withCheckedContinuation { continuation in
      PdfViewerApi.openBytes(data, nil) { continuation.resume(returning: $0) }
    }
  }

  private static func render(_ id: Int32, page: Int32) async -> (Data?, String?) {
    await withCheckedContinuation { continuation in
      PdfViewerApi.renderPage(id, page, 100) { continuation.resume(returning: ($0, $1)) }
    }
  }

  @Test func damagedDataDoesNotOpen() async {
    #expect(await Self.open(Data([1, 2, 3])) == -1)
  }

  @Test func sizesAreKnownOnceOpenAndGoneOnceClosed() async {
    let id = await Self.open(Self.makePdf(pages: 3))
    #expect(id > 0)
    #expect(PdfViewerApi.pageCount(id) == 3)
    #expect(PdfViewerApi.pageWidth(id, 2) == 200)
    #expect(PdfViewerApi.pageHeight(id, 2) == 300)
    #expect(PdfViewerApi.pageWidth(id, 3) == 0)
    #expect(PdfViewerApi.pageWidth(id, -1) == 0)
    PdfViewerApi.close(id)
    #expect(PdfViewerApi.pageCount(id) == 0)
    #expect(await Self.render(id, page: 0).0 == nil)
  }

  @Test func closingWhilePagesRenderIsSafe() async {
    for _ in 0..<20 {
      let id = await Self.open(Self.makePdf(pages: 4))
      await withTaskGroup(of: Void.self) { group in
        for page in 0..<4 {
          group.addTask { _ = await Self.render(id, page: Int32(page)) }
        }
        group.addTask { PdfViewerApi.close(id) }
      }
      #expect(PdfViewerApi.pageCount(id) == 0)
    }
  }
}
