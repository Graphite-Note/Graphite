/**
 * File: PDFTapeCovering.swift
 * ---------------------------
 * Layer: Apple
 * Description: Which strips of tape of a shown PDF are uncovered, kept in memory only, and the shown shape annotation that
 *              draws such a strip as a dashed edge instead of covering the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit
import Synchronization

/// The strips of tape of one shown document that are uncovered. It belongs to the shown document
/// (`PDFShownDocument.tapeCovering`), which is never written: uncovering a strip neither changes the PDF nor counts as an
/// edit, and every strip covers again when the PDF is next opened. A strip is known by its page and its name, so it stays
/// uncovered while it is moved, recoloured or put back by Undo.
///
/// PDFKit may draw annotations off the main thread, so the state is behind a lock.
public final class PDFTapeCovering: Sendable {
    private struct Strip: Hashable {
        let page: ObjectIdentifier
        let name: String

        init?(_ annotation: PDFAnnotation) {
            guard let page = annotation.page, let name = annotation.persistentName else { return nil }
            self.page = ObjectIdentifier(page)
            self.name = name
        }
    }

    private struct Fields {
        var uncoveredStrips = Set<Strip>()
        /// The threads that draw a picture with every strip covering now (`drawingEveryStripCovering`). The screen's own
        /// drawing on another thread goes on showing what is uncovered.
        var threadsDrawingCovered = Set<mach_port_t>()
    }

    private let fields = Mutex(Fields())

    public init() {}

    public func isUncovered(_ annotation: PDFAnnotation) -> Bool {
        fields.withLock { fields in
            guard !fields.uncoveredStrips.isEmpty, let strip = Strip(annotation), fields.uncoveredStrips.contains(strip) else { return false }
            return !fields.threadsDrawingCovered.contains(Self.currentThread)
        }
    }

    public func setUncovered(_ isUncovered: Bool, _ annotation: PDFAnnotation) {
        guard let strip = Strip(annotation) else { return }
        fields.withLock { fields in
            if isUncovered { fields.uncoveredStrips.insert(strip) } else { fields.uncoveredStrips.remove(strip) }
        }
    }

    /// Runs `draw` with every strip of the page's document drawn covering, as the file has it: a picture of a page that is
    /// kept, such as a thumbnail, does not show what a strip hides because it was uncovered at that moment.
    public static func drawingEveryStripCovering<Picture>(of page: PDFPage, _ draw: () throws -> Picture) rethrows -> Picture {
        guard let covering = (page.document as? PDFShownDocument)?.tapeCovering else { return try draw() }
        let thread = currentThread
        let isOutermost = covering.fields.withLock { fields in fields.threadsDrawingCovered.insert(thread).inserted }
        defer { if isOutermost { covering.fields.withLock { fields in _ = fields.threadsDrawingCovered.remove(thread) } } }
        return try draw()
    }

    private static var currentThread: mach_port_t { pthread_mach_thread_np(pthread_self()) }
}

public extension PDFAnnotation {
    /// Whether this is a strip of tape that is uncovered in the shown document.
    var isUncoveredTape: Bool {
        guard let document = page?.document as? PDFShownDocument, document.tapeCovering.isUncovered(self) else { return false }
        return PDFShape.isTape(self)
    }
}

/// A `/Square` or `/Line` of a document Graphite shows (`PDFAnnotationDrawingDelegate`), and the annotation of tape
/// Graphite adds: PDFKit draws it as any shape, except an uncovered strip of tape, which shows only its edge. In a
/// document that is written no strip is ever uncovered, so the file gets the appearance PDFKit makes for the shape.
final class PDFShownShapeAnnotation: PDFAnnotation {
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard isUncoveredTape, let page else {
            super.draw(with: box, in: context)
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        _ = PDFUncoveredTape.draw(self, inPageCoordinates: context)
    }
}
