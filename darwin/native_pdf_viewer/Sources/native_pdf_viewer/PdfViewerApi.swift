import Foundation
import PDFKit

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Surface Dart sees through the Objective-C runtime. Every signature must match
/// `native_pdf_viewer/Sources/native_pdf_viewer_c/pdf_viewer_api.h` exactly (selectors and block types).
@objc(PdfViewerApi)
public final class PdfViewerApi: NSObject {
  /// PDFKit documents are not thread safe, so everything that touches one runs here. Each task frees its images.
  private static let worker = DispatchQueue(
    label: "uz.plugin.native_pdf_viewer.worker", autoreleaseFrequency: .workItem)

  private struct Doc {
    let document: PDFDocument
    /// Displayed size of every page in points. Dart asks for them on the UI thread.
    let sizes: [CGSize]
  }

  private static var documents: [Int32: Doc] = [:]
  private static var nextId: Int32 = 1
  private static let lock = NSLock()

  // Open failures. The Android side reports the same numbers.
  private static let openFailed: Int32 = -1
  private static let passwordRequired: Int32 = -2
  private static let passwordWrong: Int32 = -3

  // Limits for the bookmark tree of an untrusted file. The Android reader uses the same ones.
  private static let maxOutlineItems = 10_000
  private static let maxOutlineDepth = 32

  private static let jpegQuality: CGFloat = 0.85

  /// Opens a file, asynchronously. Reports a document id, -1 when the file cannot be opened, -2 when it needs
  /// a password, or -3 when [password] is wrong.
  @objc(openFile:password:completion:)
  public static func openFile(_ path: String, _ password: String?, completion: @escaping (Int32) -> Void) {
    worker.async { completion(open(PDFDocument(url: URL(fileURLWithPath: path)), password)) }
  }

  /// Opens PDF bytes, asynchronously. Reports the same results as `openFile`.
  @objc(openBytes:password:completion:)
  public static func openBytes(_ data: Data, _ password: String?, completion: @escaping (Int32) -> Void) {
    worker.async { completion(open(PDFDocument(data: data), password)) }
  }

  @objc(pageCount:)
  public static func pageCount(_ docId: Int32) -> Int32 {
    Int32(doc(docId)?.sizes.count ?? 0)
  }

  /// Page width in PDF points as displayed (crop box, swapped when the page is rotated 90 or 270 degrees).
  @objc(pageWidth:page:)
  public static func pageWidth(_ docId: Int32, _ page: Int32) -> Double {
    Double(pageSize(docId, page).width)
  }

  /// Page height in PDF points as displayed.
  @objc(pageHeight:page:)
  public static func pageHeight(_ docId: Int32, _ page: Int32) -> Double {
    Double(pageSize(docId, page).height)
  }

  /// Renders [page] at [width] pixels wide as JPEG, asynchronously. `error` is set when `data` is nil.
  @objc(renderPage:page:width:completion:)
  public static func renderPage(
    _ docId: Int32, _ page: Int32, _ width: Int32,
    completion: @escaping (Data?, String?) -> Void
  ) {
    worker.async {
      guard let pdfPage = pdfPage(docId, page) else {
        completion(nil, "page \(page) of document \(docId) is unavailable")
        return
      }
      let shown = displayedSize(pdfPage)
      guard shown.width > 0, shown.height > 0 else {
        completion(nil, "page \(page) of document \(docId) has no size")
        return
      }
      let scale = CGFloat(width) / shown.width
      let size = CGSize(width: CGFloat(width), height: (shown.height * scale).rounded())
      guard let jpeg = renderJpeg(pdfPage, size) else {
        completion(nil, "JPEG encoding failed")
        return
      }
      completion(jpeg, nil)
    }
  }

  /// Extracts per-character boxes for [page], asynchronously. `json` is `[[char,x0,y0,x1,y1], ...]`,
  /// normalized 0..1 with a top-left origin.
  @objc(textLayer:page:completion:)
  public static func textLayer(
    _ docId: Int32, _ page: Int32,
    completion: @escaping (String?, String?) -> Void
  ) {
    worker.async {
      guard let pdfPage = pdfPage(docId, page) else {
        completion(nil, "page \(page) of document \(docId) is unavailable")
        return
      }
      let crop = pdfPage.bounds(for: .cropBox)
      let rotation = normalizedRotation(pdfPage)
      let text = (pdfPage.string ?? "") as NSString
      var glyphs: [[Any]] = []
      glyphs.reserveCapacity(text.length)
      var index = 0
      while index < text.length {
        // A surrogate pair (emoji, rare CJK) is one character: keep it whole and leave an empty glyph for its trail.
        let isPair = index + 1 < text.length && isSurrogatePair(text, at: index)
        let length = isPair ? 2 : 1
        let range = NSRange(location: index, length: length)
        // Not characterBounds(at:): it is wrong for text drawn sideways, as in landscape pages with /Rotate 90.
        let box = pdfPage.selection(for: range)?.bounds(for: pdfPage) ?? .null
        glyphs.append(glyph(text.substring(with: range), box: box, crop: crop, rotation: rotation))
        if isPair {
          glyphs.append(["", 0, 0, 0, 0])
        }
        index += length
      }
      complete(glyphs, completion)
    }
  }

  /// Reads the bookmarks, asynchronously, as `[{"title", "page", "y", "children"}, ...]`. `page` is -1 when the
  /// bookmark has no target in this document; `y` is normalized 0..1 from the page top.
  @objc(outline:completion:)
  public static func outline(_ docId: Int32, completion: @escaping (String?, String?) -> Void) {
    worker.async {
      guard let document = document(docId) else {
        completion(nil, "document \(docId) is closed")
        return
      }
      var remaining = maxOutlineItems
      let items = document.outlineRoot.map { outlineItems($0, document, depth: 0, remaining: &remaining) } ?? []
      complete(items, completion)
    }
  }

  /// Reads the links of [page], asynchronously, as `[[x0, y0, x1, y1, uri, targetPage, targetY], ...]`. A web link
  /// has a `uri` and targetPage -1; a link inside the document has an empty `uri`.
  @objc(links:page:completion:)
  public static func links(_ docId: Int32, _ page: Int32, completion: @escaping (String?, String?) -> Void) {
    worker.async {
      guard let document = document(docId), let pdfPage = pdfPage(docId, page) else {
        completion(nil, "page \(page) of document \(docId) is unavailable")
        return
      }
      let crop = pdfPage.bounds(for: .cropBox)
      let rotation = normalizedRotation(pdfPage)
      var links: [[Any]] = []
      for annotation in pdfPage.annotations where annotation.type == "Link" {
        let uri = (annotation.action as? PDFActionURL)?.url?.absoluteString ?? annotation.url?.absoluteString ?? ""
        let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination
        let target = uri.isEmpty ? self.target(destination, document) : (page: -1, y: 0)
        if uri.isEmpty && target.page < 0 { continue }
        let box = normalized(annotation.bounds, crop: crop, rotation: rotation)
        links.append([box.x0, box.y0, box.x1, box.y1, uri, target.page, target.y])
      }
      complete(links, completion)
    }
  }

  #if os(macOS)
    /// Draws into a bitmap of exactly [size] pixels. A thumbnail would be twice as large on a Retina screen.
    private static func renderJpeg(_ pdfPage: PDFPage, _ size: CGSize) -> Data? {
      guard
        let context = CGContext(
          data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(CGRect(origin: .zero, size: size))
      context.interpolationQuality = .high
      let shown = displayedSize(pdfPage)
      context.scaleBy(x: size.width / shown.width, y: size.height / shown.height)
      pdfPage.draw(with: .cropBox, to: context)
      guard let pixels = context.makeImage() else { return nil }
      return NSBitmapImageRep(cgImage: pixels)
        .representation(using: .jpeg, properties: [.compressionFactor: jpegQuality])
    }
  #else
    /// A thumbnail keeps the shape of the page inside the given size and drops the fraction of a pixel. The extra
    /// height makes the width decide, and the extra quarter keeps an inexact 300 from becoming 299.
    private static func renderJpeg(_ pdfPage: PDFPage, _ size: CGSize) -> Data? {
      let limit = CGSize(width: size.width + 0.25, height: size.height + 2)
      return pdfPage.thumbnail(of: limit, for: .cropBox).jpegData(compressionQuality: jpegQuality)
    }
  #endif

  @objc(close:)
  public static func close(_ docId: Int32) {
    lock.lock()
    let closed = documents.removeValue(forKey: docId)
    lock.unlock()
    // A task that is running now may still use the document, so the worker lets go of it last.
    worker.async { withExtendedLifetime(closed) {} }
  }

  private static func open(_ document: PDFDocument?, _ password: String?) -> Int32 {
    guard let document else { return openFailed }
    if document.isLocked {
      guard let password else { return passwordRequired }
      guard document.unlock(withPassword: password) else { return passwordWrong }
    }
    return register(document)
  }

  private static func outlineItems(
    _ parent: PDFOutline, _ document: PDFDocument, depth: Int, remaining: inout Int
  ) -> [[String: Any]] {
    guard depth < maxOutlineDepth else { return [] }
    var items: [[String: Any]] = []
    for index in 0..<parent.numberOfChildren {
      guard remaining > 0 else { break }
      guard let item = parent.child(at: index) else { continue }
      remaining -= 1
      let target = target(item.destination ?? (item.action as? PDFActionGoTo)?.destination, document)
      items.append([
        "title": item.label ?? "",
        "page": target.page,
        "y": target.y,
        "children": outlineItems(item, document, depth: depth + 1, remaining: &remaining),
      ])
    }
    return items
  }

  /// Page index and normalized top of [destination], or page -1 when it does not lead into [document].
  private static func target(_ destination: PDFDestination?, _ document: PDFDocument) -> (page: Int, y: Double) {
    guard let destination, let page = destination.page else { return (-1, 0) }
    let index = document.index(for: page)
    guard index != NSNotFound, index < document.pageCount else { return (-1, 0) }
    // A destination without a coordinate goes to the page top.
    guard destination.point.y != kPDFDestinationUnspecifiedValue else { return (index, 0) }
    let crop = page.bounds(for: .cropBox)
    let point = CGRect(x: crop.minX, y: destination.point.y, width: 0, height: 0)
    return (index, normalized(point, crop: crop, rotation: normalizedRotation(page)).y0)
  }

  private static func complete(_ value: Any, _ completion: (String?, String?) -> Void) {
    guard let data = try? JSONSerialization.data(withJSONObject: value), let json = String(data: data, encoding: .utf8)
    else {
      completion(nil, "JSON encoding failed")
      return
    }
    completion(json, nil)
  }

  private static func register(_ document: PDFDocument) -> Int32 {
    // Dart lays out all pages at once, so measure them here on the worker and not on the UI thread.
    let sizes = (0..<document.pageCount).map { index in
      autoreleasepool { document.page(at: index).map(displayedSize) ?? .zero }
    }
    lock.lock()
    defer { lock.unlock() }
    let id = nextId
    nextId += 1
    documents[id] = Doc(document: document, sizes: sizes)
    return id
  }

  private static func doc(_ docId: Int32) -> Doc? {
    lock.lock()
    defer { lock.unlock() }
    return documents[docId]
  }

  private static func pageSize(_ docId: Int32, _ page: Int32) -> CGSize {
    guard let sizes = doc(docId)?.sizes, sizes.indices.contains(Int(page)) else { return .zero }
    return sizes[Int(page)]
  }

  /// Only for the worker.
  private static func document(_ docId: Int32) -> PDFDocument? {
    doc(docId)?.document
  }

  /// Only for the worker.
  private static func pdfPage(_ docId: Int32, _ page: Int32) -> PDFPage? {
    guard let document = document(docId), page >= 0, Int(page) < document.pageCount else { return nil }
    return document.page(at: Int(page))
  }

  private static func clamp(_ value: CGFloat) -> Double {
    Double(min(max(value, 0), 1))
  }

  /// Page size as the user sees it. PDF /Rotate turns the page clockwise, so 90 and 270 swap the sides.
  private static func displayedSize(_ pdfPage: PDFPage) -> CGSize {
    let crop = pdfPage.bounds(for: .cropBox)
    return normalizedRotation(pdfPage) % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
  }

  private static func normalizedRotation(_ pdfPage: PDFPage) -> Int {
    ((pdfPage.rotation % 360) + 360) % 360
  }

  private static func isSurrogatePair(_ text: NSString, at index: Int) -> Bool {
    UTF16.isLeadSurrogate(text.character(at: index)) && UTF16.isTrailSurrogate(text.character(at: index + 1))
  }

  /// One glyph entry `[char, x0, y0, x1, y1]`. The box is normalized to the displayed page, top-left origin.
  private static func glyph(_ char: String, box: CGRect, crop: CGRect, rotation: Int) -> [Any] {
    guard !box.isNull, box.width > 0 || box.height > 0 else {
      return [char, 0, 0, 0, 0]
    }
    let shown = normalized(box, crop: crop, rotation: rotation)
    return [char, shown.x0, shown.y0, shown.x1, shown.y1]
  }

  /// Maps a user-space [box] to the displayed page: normalized 0..1, top-left origin.
  private static func normalized(
    _ box: CGRect, crop: CGRect, rotation: Int
  ) -> (x0: Double, y0: Double, x1: Double, y1: Double) {
    let left = clamp((box.minX - crop.minX) / crop.width)
    let right = clamp((box.maxX - crop.minX) / crop.width)
    let top = clamp((crop.maxY - box.maxY) / crop.height)
    let bottom = clamp((crop.maxY - box.minY) / crop.height)
    let a = rotated(left, top, rotation: rotation)
    let b = rotated(right, bottom, rotation: rotation)
    return (min(a.x, b.x), min(a.y, b.y), max(a.x, b.x), max(a.y, b.y))
  }

  /// Maps a normalized point of the unrotated page into the displayed page (PDF /Rotate is clockwise).
  private static func rotated(_ x: Double, _ y: Double, rotation: Int) -> (x: Double, y: Double) {
    switch rotation {
    case 90: return (1 - y, x)
    case 180: return (1 - x, 1 - y)
    case 270: return (y, 1 - x)
    default: return (x, y)
    }
  }
}
