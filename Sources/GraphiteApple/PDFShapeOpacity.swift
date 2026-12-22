/**
 * File: PDFShapeOpacity.swift
 * ---------------------------
 * Layer: Apple
 * Description: How opaque the line and the inside of a PDF shape are, and a mark on text, which PDFKit does not tell:
 *              read from the appearance the file draws it with, or from its dictionary.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import CoreGraphics
import Foundation
import PDFKit

/// How opaque a shape's line and inside are, from 0 to 1.
///
/// Another application writes it in the appearance, beside `/CA` and `/ca` or (as Preview does, through PDFKit) alone.
/// PDFKit gives neither back, so a shape written again would become opaque. Graphite writes it as the alpha of the
/// annotation's colours, which PDFKit puts into the appearance it draws, where it is read from the next time.
public struct PDFShapeOpacity: Sendable, Equatable {
    public var line: Double
    public var inside: Double

    public static let opaque = PDFShapeOpacity(line: 1, inside: 1)

    public init(line: Double, inside: Double) {
        self.line = Self.bounded(line)
        self.inside = Self.bounded(inside)
    }

    /// The opacity of a shape on a page. It looks through the dictionaries of the page's annotations, so it is read
    /// when a shape is changed, not for every shape the pointer passes.
    public init(of annotation: PDFAnnotation) {
        // A shape without a colour (`/C`, `/IC`) has a wholly transparent one here, which tells nothing of its opacity.
        func writtenOpacity(_ alpha: CGFloat?) -> Double? { alpha.flatMap { alpha in alpha > 0 ? Double(alpha) : nil } }
        let line = writtenOpacity(annotation.color.cgColor.alpha), inside = writtenOpacity(annotation.interiorColor?.cgColor.alpha)
        // A shape changed since the file was read has its opacity in its colours.
        let written = PDFShapeOpacity(line: line ?? inside ?? 1, inside: inside ?? line ?? 1)
        self = written == .opaque ? Self.inFile(of: annotation) ?? .opaque : written
        // What an appearance fills of a shape that has no inside is not what an inside given to it later looks like.
        if inside == nil { self.inside = self.line }
    }

    /// The opacity of a highlight, underline or strikethrough on a page, more than 0 and up to 1. A mark is one colour,
    /// filled or drawn as a line, so what its appearance draws tells it, and `/CA` only without an appearance to read.
    static func ofTextMark(_ annotation: PDFAnnotation) -> Double {
        let written = Double(annotation.color.cgColor.alpha)
        if written > 0, written < 1 { return written }
        let inFile = PDFAnnotationFileEntries.withFileDictionary(of: annotation) { dictionary in
            let drawn = drawnOpacity(of: annotation, in: dictionary)
            return drawn.inside ?? drawn.line ?? number("CA", in: dictionary)
        }
        guard let inFile, inFile > 0 else { return 1 }
        return bounded(inFile)
    }

    /// The number written under `key`. PDFKit shows a shape without an appearance whatever `/CA` says: one written wholly
    /// transparent stays visible, so nil for it.
    private static func number(_ key: String, in dictionary: CGPDFDictionaryRef) -> Double? {
        var number: CGPDFReal = 0
        return CGPDFDictionaryGetNumber(dictionary, key, &number) && number > 0 ? Double(number) : nil
    }

    private static func drawnOpacity(of annotation: PDFAnnotation, in dictionary: CGPDFDictionaryRef) -> (line: Double?, inside: Double?) {
        var appearances: CGPDFDictionaryRef?, appearance: CGPDFStreamRef?
        guard CGPDFDictionaryGetDictionary(dictionary, "AP", &appearances), let appearances,
              CGPDFDictionaryGetStream(appearances, "N", &appearance), let appearance, let page = annotation.page?.pageRef else { return (nil, nil) }
        return AppearanceOpacityReading.opacity(of: appearance, on: page)
    }

    private static func bounded(_ opacity: Double) -> Double {
        opacity.isFinite ? min(1, max(0, opacity)) : 1
    }

    /// What the appearance draws comes first, as readers show it and disregard `/CA` where there is one.
    private static func inFile(of annotation: PDFAnnotation) -> PDFShapeOpacity? {
        PDFAnnotationFileEntries.withFileDictionary(of: annotation) { dictionary in
            let drawn = drawnOpacity(of: annotation, in: dictionary)
            // Without a value of its own the inside is as opaque as the line.
            guard let line = drawn.line ?? number("CA", in: dictionary) ?? drawn.inside else { return nil }
            return PDFShapeOpacity(line: line, inside: drawn.inside ?? number("ca", in: dictionary) ?? line)
        }
    }
}

/// Reads an appearance's drawing commands for the opacity its first line and its first filled area are drawn with.
private final class AppearanceOpacityReading {
    private struct Opacity {
        var stroking = 1.0
        var filling = 1.0
    }

    private var current = Opacity()
    private var saved: [Opacity] = []
    private var line: Double?
    private var inside: Double?

    /// A file's commands may save the state without end; a shape's appearance saves it a few times.
    private static let maximumSavedCount = 64

    /// Nil for what the appearance does not draw itself, both for one that shows a picture or another form.
    static func opacity(of appearance: CGPDFStreamRef, on page: CGPDFPage) -> (line: Double?, inside: Double?) {
        guard let streamDictionary = CGPDFStreamGetDictionary(appearance), let table = CGPDFOperatorTableCreate() else { return (nil, nil) }
        var resources: CGPDFDictionaryRef?
        // One without resources names none; its own dictionary then stands in for them.
        if !CGPDFDictionaryGetDictionary(streamDictionary, "Resources", &resources) { resources = streamDictionary }
        let reading = AppearanceOpacityReading()
        reading.addCommands(to: table)
        let pageStream = CGPDFContentStreamCreateWithPage(page)
        let contentStream = CGPDFContentStreamCreateWithStream(appearance, resources ?? streamDictionary, pageStream)
        let scanner = CGPDFScannerCreate(contentStream, table, Unmanaged.passUnretained(reading).toOpaque())
        defer {
            CGPDFScannerRelease(scanner)
            CGPDFContentStreamRelease(contentStream)
            CGPDFContentStreamRelease(pageStream)
            CGPDFOperatorTableRelease(table)
        }
        // A damaged end does not take back what was drawn before it.
        _ = withExtendedLifetime(reading) { CGPDFScannerScan(scanner) }
        return (reading.line, reading.inside)
    }

    private func addCommands(to table: CGPDFOperatorTableRef) {
        CGPDFOperatorTableSetCallback(table, "q") { _, information in
            AppearanceOpacityReading.at(information).save()
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, information in
            AppearanceOpacityReading.at(information).restore()
        }
        CGPDFOperatorTableSetCallback(table, "gs") { scanner, information in
            AppearanceOpacityReading.at(information).useGraphicsState(namedIn: scanner)
        }
        for command in ["S", "s"] {
            CGPDFOperatorTableSetCallback(table, command) { _, information in AppearanceOpacityReading.at(information).drawLine() }
        }
        for command in ["f", "F", "f*"] {
            CGPDFOperatorTableSetCallback(table, command) { _, information in AppearanceOpacityReading.at(information).fill() }
        }
        for command in ["B", "B*", "b", "b*"] {
            CGPDFOperatorTableSetCallback(table, command) { _, information in
                let reading = AppearanceOpacityReading.at(information)
                reading.fill()
                reading.drawLine()
            }
        }
    }

    private static func at(_ information: UnsafeMutableRawPointer?) -> AppearanceOpacityReading {
        guard let information else { preconditionFailure("The scanner is made with a reading.") }
        return Unmanaged<AppearanceOpacityReading>.fromOpaque(information).takeUnretainedValue()
    }

    private func save() {
        if saved.count < Self.maximumSavedCount { saved.append(current) }
    }

    private func restore() {
        if let former = saved.popLast() { current = former }
    }

    private func drawLine() {
        if line == nil { line = current.stroking }
    }

    private func fill() {
        if inside == nil { inside = current.filling }
    }

    private func useGraphicsState(namedIn scanner: CGPDFScannerRef) {
        var name: UnsafePointer<CChar>?, state: CGPDFDictionaryRef?
        guard CGPDFScannerPopName(scanner, &name), let name,
              let resource = CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), "ExtGState", name),
              CGPDFObjectGetValue(resource, .dictionary, &state), let state else { return }
        var opacity: CGPDFReal = 1
        if CGPDFDictionaryGetNumber(state, "CA", &opacity) { current.stroking = Double(opacity) }
        if CGPDFDictionaryGetNumber(state, "ca", &opacity) { current.filling = Double(opacity) }
    }
}
