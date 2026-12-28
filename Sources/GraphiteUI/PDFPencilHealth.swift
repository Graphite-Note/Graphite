/**
 * File: PDFPencilHealth.swift
 * ---------------------------
 * Layer: UI
 * Description: Puts a PDF right that takes no line of Apple Pencil, and takes down a popover left over its pages, with a record
 *              of what the PDF looked like.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */
#if os(iOS)
import UIKit
import os
import GraphiteApple

/// The part of a PDF's health monitor (`PDFPaneHealthMonitor`) that follows Apple Pencil.
///
/// Two lines in a row that began no stroke have the page's recognizers reset, and a third has the view built again
/// (`PencilAnswerWatch`). A popover that stays though the page beside it was touched twice is taken down
/// (`LeftoverPopoverWatch`), as it keeps every touch from the page.
@MainActor
final class PDFPencilHealth {
    private static let log = Logger(subsystem: "com.graphite.study", category: "PDFPencilHealth")

    /// Called with the place of the last line in the window when resetting the recognizers did not help.
    var pageStillTakesNoPencil: ((CGPoint) -> Void)?
    private weak var coordinator: PDFAnnotationCoordinator?
    private weak var pdfView: GraphitePDFDisplayView?
    private let answerWatch = PencilAnswerWatch()
    private let popoverWatch = LeftoverPopoverWatch()
    /// The gestures the monitor followed last, for a record.
    private var recentGestures: [String] = []

    init(coordinator: PDFAnnotationCoordinator, pdfView: GraphitePDFDisplayView, observer: PDFTouchSequenceObserver) {
        self.coordinator = coordinator
        self.pdfView = pdfView
        observer.pencilTouchChanged = { [weak self] touch in
            guard let self, let pdfView = self.pdfView, let coordinator = self.coordinator else { return }
            answerWatch.follow(touch, in: pdfView, isWriting: coordinator.isWriting)
        }
        observer.touchLanded = { [weak self] touch in
            guard let self, let window = self.pdfView?.window else { return }
            popoverWatch.touchBegan(at: touch.location(in: nil), in: window, now: PencilActivity.now)
        }
        answerWatch.pageStoppedTakingPencil = { [weak self] step, location in self?.pageStoppedTakingPencil(step, at: location) }
    }

    /// Counts the lines lifted a moment ago and looks for a popover left over the page; the monitor asks once a second.
    func check(recentGestures: [String]) {
        self.recentGestures = recentGestures
        let now = PencilActivity.now
        answerWatch.settleLines(now: now)
        guard let window = pdfView?.window, let popoverName = popoverWatch.dismissLeftover(in: window, now: now) else { return }
        record(action: "Took down \(popoverName), left over the page though it was touched beside", at: .zero)
    }

    private func pageStoppedTakingPencil(_ step: UnansweredPencilLineCount.Step, at location: CGPoint) {
        guard let pdfView, let coordinator else { return }
        // An embedded PDF is not built again on its own, so its recognizers are reset once more.
        guard step == .resetRecognizers || coordinator.isEmbedded else {
            pageStillTakesNoPencil?(location)
            return
        }
        // Written down first, as it was while the page took no line.
        record(action: "Reset the page's recognizers: Apple Pencil's lines began no stroke", at: location)
        coordinator.resetForPencil()
        for recognizer in PDFTouchEvidence.recognizers(in: pdfView) where recognizer.isEnabled {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    private func record(action: String, at location: CGPoint) {
        guard let pdfView, let coordinator else { return }
        Self.log.error("Repaired the PDF for Apple Pencil: \(action, privacy: .public)")
        var fields = PDFTouchEvidence.describe(touchAt: location, pdfView: pdfView, coordinator: coordinator)
        fields["repairs"] = [action]
        fields["recentGestures"] = recentGestures
        DiagnosticRecords.write(kind: "PDFRepairedForPencil", fields: fields)
    }
}

extension PDFAnnotationCoordinator {
    /// Records the pages' ink and gives every canvas its settings again, before their recognizers are reset for a Pencil
    /// that draws nothing.
    fileprivate func resetForPencil() {
        PencilActivity.forgetPencil()
        for canvas in canvasesByPage.values {
            recordUnrecordedInk(of: canvas)
            configure(canvas)
        }
    }
}
#endif
