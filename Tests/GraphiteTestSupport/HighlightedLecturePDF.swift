/**
 * File: HighlightedLecturePDF.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A made-up lecture as a PDF with text and one highlighted sentence, for tests of links to highlights.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import CoreText
import GraphiteApple
import PDFKit

/// A three-page lecture whose second page has a highlighted sentence, as text a PDF reader
/// can select. Everything in it is made up.
public enum HighlightedLecturePDF {
    public static let pageSize = CGSize(width: 400, height: 600)
    /// Zero-based.
    public static let highlightedPageIndex = 1
    public static let highlightedText = "the bandwidth falls"
    /// The lines of each page and the height of their baselines.
    public static let lines: [(text: String, baseline: CGFloat)] = [
        ("As the gain grows,", 320), ("the bandwidth falls", 290), ("by the same factor.", 260), ("Far below, another remark.", 60),
    ]
    private static let leftMargin: CGFloat = 40
    private static let fontSize: CGFloat = 18

    /// The PDF's bytes, with its highlight.
    public static func data() -> Data? {
        guard let document = document() else { return nil }
        return document.dataRepresentation()
    }

    /// The PDF with its highlight, not saved anywhere.
    public static func document() -> PDFDocument? {
        let pages = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: pages as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        for _ in 0..<3 {
            context.beginPDFPage(nil)
            for line in lines {
                let text = NSAttributedString(string: line.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
                context.textPosition = CGPoint(x: leftMargin, y: line.baseline)
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        guard let document = PDFDocument(data: pages as Data), let page = document.page(at: highlightedPageIndex),
              let bounds = bounds(of: highlightedText, on: page) else { return nil }
        page.addAnnotation(highlight(over: bounds))
        return document
    }

    /// Where a passage is on a page.
    public static func bounds(of text: String, on page: PDFPage) -> CGRect? {
        let range = ((page.string ?? "") as NSString).range(of: text)
        return range.location == NSNotFound ? nil : page.selection(for: range)?.bounds(for: page)
    }

    private static func highlight(over bounds: CGRect) -> PDFAnnotation {
        let highlight = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
        let corners = [CGPoint(x: 0, y: bounds.height), CGPoint(x: bounds.width, y: bounds.height), CGPoint(x: 0, y: 0), CGPoint(x: bounds.width, y: 0)]
        #if canImport(UIKit)
        highlight.quadrilateralPoints = corners.map { corner in NSValue(cgPoint: corner) }
        #else
        highlight.quadrilateralPoints = corners.map { corner in NSValue(point: corner) }
        #endif
        highlight.color = .init(red: 1, green: 0.85, blue: 0, alpha: 1)
        return highlight
    }
}
