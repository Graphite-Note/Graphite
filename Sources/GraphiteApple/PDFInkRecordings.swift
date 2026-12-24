/**
 * File: PDFInkRecordings.swift
 * ----------------------------
 * Layer: Apple
 * Description: The hidden /Link of a PDF page to each recording its ink was written during, reading from a file which
 *              recordings those are and when every stroke was written, and giving a closed PDF's pages a new recording.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import PDFKit
import PencilKit
import GraphiteCore

/// A page whose ink was written during a recording keeps one annotation for it: a standard `/Link` whose address is the
/// audio file's (`InkRecording.address`), with the stretch of the clock the recording took under `inkRecordingKey`. The
/// annotation is hidden, so no reader shows or follows it. An import writes it before the page's ink; a page written on in
/// Graphite gets it after its other annotations (`PDFEdit.addInkRecording`).
///
/// When a stroke was written is not written there: it is the stroke's own PencilKit date, in the page's re-editing record.
/// The link belongs to the page and not to the ink, so an edit of the ink never touches it and Undo has nothing to
/// restore; a page moved, duplicated, exported or given other paper takes it along as it does its other annotations.
extension PDFPageManager {
    /// On the hidden `/Link` to a recording: the stretch of the clock it took (`InkRecording.spanText`).
    public static let inkRecordingKey = PDFAnnotationKey(rawValue: PDFTypedAnnotationText.inkRecordingKey)

    /// The side of the link's rectangle, in points: PDF viewers may drop an annotation without an area.
    private static let inkRecordingLinkSide: CGFloat = 1

    /// The recording an annotation says its page's ink was written during; nil for any other annotation.
    public static func inkRecording(of annotation: PDFAnnotation) -> InkRecording? {
        guard let spanText = annotation.value(forAnnotationKey: inkRecordingKey) as? String,
              let address = annotation.url?.absoluteString else { return nil }
        return InkRecording(address: address, spanText: spanText)
    }

    /// Says on the page that some of its ink was written during `recording`.
    static func addInkRecording(_ recording: InkRecording, to page: PDFPage) {
        guard let address = URL(string: recording.address), let spanText = recording.spanText else { return }
        let corner = page.bounds(for: .cropBox).origin
        let link = PDFAnnotation(bounds: CGRect(origin: corner, size: CGSize(width: inkRecordingLinkSide, height: inkRecordingLinkSide)),
                                 forType: .link, withProperties: nil)
        link.url = address
        link.shouldDisplay = false
        link.shouldPrint = false
        let border = PDFBorder()
        border.lineWidth = 0
        link.border = border
        link.setPersistentName("ink-recording-" + UUID().uuidString)
        link.setValue(spanText, forAnnotationKey: inkRecordingKey)
        page.addAnnotation(link)
    }

    /// Gives the page's links to the recording at `address` its new address, as when the audio file was moved.
    static func relinkInkRecordings(at address: String, to newAddress: String, on page: PDFPage) {
        guard let newLocation = URL(string: newAddress) else { return }
        for annotation in page.annotations where inkRecording(of: annotation)?.address == address { annotation.url = newLocation }
    }

    /// The edits that give the page's links to recordings the address `rewrite` returns for theirs (`sectionLinkEdits`).
    static func inkRecordingEdits(forPageAt pageIndex: Int, annotations: [PDFAnnotation], rewriting rewrite: (String) -> String?) -> [PDFEdit] {
        var addresses: [String] = []
        for annotation in annotations {
            guard let address = inkRecording(of: annotation)?.address, !addresses.contains(address) else { continue }
            addresses.append(address)
        }
        return addresses.compactMap { address in
            guard let newAddress = rewrite(address), newAddress != address, URL(string: newAddress) != nil else { return nil }
            return .relinkInkRecordings(page: pageIndex, from: address, to: newAddress)
        }
    }
}

/// Reads from a PDF's file which recordings its ink was written during and when its strokes were written, with Core
/// Graphics: no annotation is made, and only one page's strokes are in memory at a time. Long for a whole notebook; run it
/// away from the main actor.
public enum PDFInkRecordingReader {
    /// Nothing for a file that cannot be read, or needs a password.
    public static func recordings(at fileLocation: URL) -> [InkRecording] {
        guard let document = CGPDFDocument(fileLocation as CFURL), document.isUnlocked else { return [] }
        return PDFTypedAnnotationText.inkRecordings(of: document)
    }

    /// The pages of the file, by index, with ink written during `recording` that do not name it yet.
    public static func pagesToLink(to recording: InkRecording, at fileLocation: URL) throws -> [Int] {
        guard let document = CGPDFDocument(fileLocation as CFURL), document.isUnlocked else { return [] }
        let linkedPages = PDFTypedAnnotationText.pageIndices(of: document, linkedTo: recording)
        return try strokeDates(at: fileLocation).enumerated().compactMap { pageIndex, dates in
            guard !linkedPages.contains(pageIndex), dates.contains(where: { date in recording.seconds(ofWritingAt: date) != nil }) else { return nil }
            return pageIndex
        }
    }

    /// The date of each stroke of each page, in seconds since the reference date. Stops when its task is cancelled.
    public static func strokeDates(at fileLocation: URL) throws -> [[Double]] {
        guard let document = CGPDFDocument(fileLocation as CFURL), document.isUnlocked else { return [] }
        return try (0..<document.numberOfPages).map { pageIndex in
            try Task.checkCancellation()
            return autoreleasepool { document.page(at: pageIndex + 1)?.dictionary.map(strokeDates(onPage:)) ?? [] }
        }
    }

    private static func strokeDates(onPage pageDictionary: CGPDFDictionaryRef) -> [Double] {
        var annotations: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(pageDictionary, "Annots", &annotations), let annotations else { return [] }
        var dates: [Double] = []
        for annotationIndex in 0..<CGPDFArrayGetCount(annotations) {
            var annotation: CGPDFDictionaryRef?
            var encodedDrawing: CGPDFStringRef?
            guard CGPDFArrayGetDictionary(annotations, annotationIndex, &annotation), let annotation,
                  CGPDFDictionaryGetString(annotation, PDFPageManager.drawingKey.rawValue, &encodedDrawing), let encodedDrawing,
                  CGPDFStringGetLength(encodedDrawing) <= PDFInkGroups.maximumEncodedDrawingBytes,
                  let text = CGPDFStringCopyTextString(encodedDrawing) as String?, let drawingData = Data(base64Encoded: text),
                  let drawing = try? PKDrawing(data: drawingData) else { continue } // A damaged record has no dates to read.
            dates += drawing.strokes.map { stroke in stroke.path.creationDate.timeIntervalSinceReferenceDate }
        }
        return dates
    }
}

/// Why the pages of a PDF cannot name a recording they were written on during.
public enum RecordedWritingError: LocalizedError, Equatable {
    case unreadable
    /// Protected or signed by another app since it was written on: it is kept as that app left it.
    case passwordProtected
    case digitallySigned
    case onlyInICloud

    public var errorDescription: String? {
        switch self {
        case .unreadable: "The PDF cannot be read."
        case .passwordProtected: "The PDF is protected by a password."
        case .digitallySigned: "The PDF is digitally signed."
        case .onlyInICloud: "The PDF is in iCloud and not on this device."
        }
    }
}

extension PDFFileService {
    /// Names `recording` on the pages of the PDF at `location`, which is open nowhere, that were written on during it. The
    /// file is replaced atomically, and only if no one changed it since it was read; once changed, it is read again.
    /// - Returns: Whether the file was written; false when no page has ink from the recording that does not name it.
    public func linkWriting(inPDFAt location: URL, to recording: InkRecording) throws -> Bool {
        do {
            return try linkWritingOnce(inPDFAt: location, to: recording)
        } catch GraphiteError.conflict {
            return try linkWritingOnce(inPDFAt: location, to: recording)
        }
    }

    private func linkWritingOnce(inPDFAt location: URL, to recording: InkRecording) throws -> Bool {
        let revision = try FileRevision.read(location)
        guard let document = CGPDFDocument(location as CFURL) else { throw RecordedWritingError.unreadable }
        guard !document.isEncrypted else { throw RecordedWritingError.passwordProtected }
        let pageIndices = try PDFInkRecordingReader.pagesToLink(to: recording, at: location)
        guard !pageIndices.isEmpty else { return false }
        guard !PDFStructureInspection.hasDigitalSignature(in: location) else { throw RecordedWritingError.digitallySigned }
        _ = try save(url: location, revision: revision, edits: pageIndices.map { pageIndex in .addInkRecording(page: pageIndex, recording: recording) })
        return true
    }
}

/// One page's writing as a replay draws it: its strokes in drawing order, in the page's points from its top-left corner
/// before the page is turned, and when each was written.
public struct InkReplayPageInk: Sendable {
    public let strokes: [PKStroke]
    /// What each stroke covers, so a tap asks only the strokes near it for their points.
    public let strokeBounds: [CGRect]
    public let times: InkReplayPageTimes
    public let pageSize: CGSize

    public init(strokes: [PKStroke], recording: InkRecording, pageSize: CGSize) {
        self.strokes = strokes
        self.pageSize = pageSize
        strokeBounds = strokes.map(\.renderBounds)
        times = InkReplayPageTimes(secondsByStroke: strokes.map { stroke in recording.seconds(ofWritingAt: stroke.path.creationDate) })
    }

    /// When the topmost stroke within `tolerance` of `point` was written; nil where no writing made during the recording is.
    public func secondsOfWriting(near point: CGPoint, tolerance: CGFloat) -> Double? {
        for strokeIndex in strokes.indices.reversed() {
            guard let seconds = times.secondsByStroke[strokeIndex],
                  strokeBounds[strokeIndex].insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { continue }
            let stroke = strokes[strokeIndex]
            let isNear = stroke.path.interpolatedPoints(by: .distance(max(1, tolerance / 2))).contains { strokePoint in
                let location = strokePoint.location.applying(stroke.transform)
                return hypot(location.x - point.x, location.y - point.y) <= tolerance + strokePoint.size.width / 2
            }
            if isNear { return seconds }
        }
        return nil
    }
}

/// Reads the pages a replay shows from a copy of the file of its own, away from the main actor, so the shown document is
/// left alone. The copy's pages and annotations go with the reader.
public actor InkReplayPageReader {
    private let fileLocation: URL
    private var openedDocument: PDFDocument?

    public init(fileLocation: URL) { self.fileLocation = fileLocation }

    /// The page's ink; nil for a page without any, whose ink Graphite cannot edit again and so does not know the strokes of,
    /// or that has Graphite ink of another group besides, as after another app changed it: such a page shows as it is.
    public func ink(ofPageAt pageIndex: Int, recording: InkRecording) -> InkReplayPageInk? {
        if openedDocument == nil { openedDocument = PDFDocument(url: fileLocation) }
        guard let page = openedDocument?.page(at: pageIndex), let group = PDFInkGroups.editableGroup(on: page),
              !page.annotations.contains(where: { annotation in Self.isInk(annotation, ofAnotherGroupThan: group.group) }),
              let strokes = PDFPageInkTracker.restoring(group)?.drawing.strokes, !strokes.isEmpty else { return nil }
        return InkReplayPageInk(strokes: strokes, recording: recording, pageSize: page.bounds(for: .cropBox).size)
    }

    private static func isInk(_ annotation: PDFAnnotation, ofAnotherGroupThan group: String) -> Bool {
        guard let annotationGroup = annotation.value(forAnnotationKey: PDFPageManager.groupKey) as? String else { return false }
        return annotationGroup != group
    }
}
