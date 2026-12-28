/**
 * File: PencilAnswerWatch.swift
 * -----------------------------
 * Layer: UI
 * Description: Tells when Apple Pencil draws over a page and no stroke begins, or a popover stays over the page though
 *              it was touched beside, so the PDF's health monitor can make the page take the Pencil again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */
import Foundation
import CoreGraphics

/// Counts the lines Apple Pencil drew over a page with a pen in use that began no stroke
/// (`PDFPaneHealthMonitor`). One that began a stroke starts the count again.
struct UnansweredPencilLineCount {
    enum Step: Equatable {
        case leave
        case resetRecognizers
        case buildViewAgain
    }

    /// Lines in a row without a stroke before the page's recognizers are reset. One alone may be a line the system
    /// took for a gesture of its own.
    static let linesBeforeReset = 2
    /// They count in a row only within this long of each other.
    static let windowSeconds: TimeInterval = 20
    /// How far the Pencil moves before a line is one to answer: a tap may rightly draw nothing.
    static let answerableMovementPoints: CGFloat = 16

    private var unansweredTimes: [TimeInterval] = []
    private var hasReset = false

    /// Adds a line that lifted at `time`. After a reset that did not help, the next unanswered line has the view built again.
    mutating func add(movement: CGFloat, beganStroke: Bool, at time: TimeInterval) -> Step {
        guard !beganStroke else {
            self = UnansweredPencilLineCount()
            return .leave
        }
        guard movement >= Self.answerableMovementPoints else { return .leave }
        if let lastTime = unansweredTimes.last, time - lastTime > Self.windowSeconds { self = UnansweredPencilLineCount() }
        unansweredTimes.append(time)
        if hasReset {
            self = UnansweredPencilLineCount()
            return .buildViewAgain
        }
        guard unansweredTimes.count >= Self.linesBeforeReset else { return .leave }
        hasReset = true
        return .resetRecognizers
    }
}

#if os(iOS)
import UIKit
import PencilKit

/// Follows each touch of Apple Pencil on one PDF's pages, told of it by the monitor's recognizer on the window.
///
/// Reported from an iPad on 2026-12-26 (Graphite-Note/Graphite#403): after changing from the fountain pen to the pencil and to
/// the pen in the fixed bar, the Pencil drew nothing until Graphite was quit. The Pencil's touches were followed by
/// nothing that could notice, as the monitor counts fingers only.
@MainActor
final class PencilAnswerWatch {
    /// PencilKit begins a stroke while the Pencil is down; asked this long after the lift, a late one is counted too.
    static let answerDelaySeconds: TimeInterval = 0.3

    private struct Line {
        weak var canvas: PDFPageCanvasView?
        let strokesBegun: Int
        let startLocation: CGPoint
        var movement: CGFloat = 0
        /// When and where in the window the Pencil lifted; nil while it is down.
        var lift: (time: TimeInterval, location: CGPoint)?
    }

    /// Called with what to do when lines drew nothing, and where the last one lifted in the window.
    var pageStoppedTakingPencil: ((UnansweredPencilLineCount.Step, CGPoint) -> Void)?
    private var line: Line?
    /// Lifted, and waiting for `answerDelaySeconds` to pass.
    private var liftedLines: [Line] = []
    private var unansweredLines = UnansweredPencilLineCount()

    /// A touch of the Pencil landed, moved, lifted or was cancelled, in the window of a PDF.
    func follow(_ touch: UITouch, in pdfView: UIView, isWriting: Bool) {
        let location = touch.location(in: nil)
        switch touch.phase {
        case .began:
            line = isWriting ? line(beganBy: touch, at: location, in: pdfView) : nil
        case .ended:
            follow(movementTo: location)
            guard var liftedLine = line else { return }
            liftedLine.lift = (PencilActivity.now, location)
            liftedLines.append(liftedLine)
            line = nil
        case .cancelled:
            // The system took the touch for a gesture of its own, or a stroke was taken back.
            line = nil
        default:
            follow(movementTo: location)
        }
    }

    private func follow(movementTo location: CGPoint) {
        guard var followedLine = line else { return }
        followedLine.movement = max(followedLine.movement, hypot(location.x - followedLine.startLocation.x, location.y - followedLine.startLocation.y))
        line = followedLine
    }

    /// A line on a page canvas with a pen, a pencil or a marker in use; nil for anything else, which rightly begins no stroke.
    private func line(beganBy touch: UITouch, at location: CGPoint, in pdfView: UIView) -> Line? {
        guard let touchedView = touch.view, touchedView.isDescendant(of: pdfView), !touchedView.isInSelectionFrameForHealth,
              !(touchedView is UIControl), let canvas = touchedView.enclosingCanvasForHealth,
              canvas.chosenTool is PKInkingTool, !canvas.usesGraphiteTool, !canvas.isRestoringStoredInk else { return nil }
        return Line(canvas: canvas, strokesBegun: canvas.strokesBegun, startLocation: location)
    }

    /// Counts the lines lifted long enough ago; the monitor asks once a second.
    func settleLines(now: TimeInterval) {
        while let line = liftedLines.first, let lift = line.lift, now - lift.time >= Self.answerDelaySeconds {
            liftedLines.removeFirst()
            guard let canvas = line.canvas else { continue }
            let step = unansweredLines.add(movement: line.movement, beganStroke: canvas.strokesBegun != line.strokesBegun, at: lift.time)
            guard step != .leave else { continue }
            // Lines begun before the page is put right say nothing about whether that helped.
            liftedLines.removeAll()
            self.line = nil
            pageStoppedTakingPencil?(step, lift.location)
        }
    }
}

/// Takes down a popover that stays though the page beside it was touched. UIKit dismisses a popover at the first touch
/// outside it; one left behind when the control it points at went away keeps every touch from the page.
@MainActor
final class LeftoverPopoverWatch {
    /// Touches beside the same popover, in a row, before it is taken down.
    static let touchesBeforeDismissal = 2
    /// The first touch dismisses a popover that works, which takes its animation.
    static let dismissalSeconds: TimeInterval = 1

    private weak var popover: UIViewController?
    private var touchesBeside = 0
    private var lastTouchTime: TimeInterval = -.infinity

    func touchBegan(at location: CGPoint, in window: UIWindow, now: TimeInterval) {
        guard let presented = Self.topPopover(in: window), let presentedView = presented.viewIfLoaded, presentedView.window != nil,
              !presentedView.convert(presentedView.bounds, to: nil).contains(location) else {
            popover = nil
            touchesBeside = 0
            return
        }
        if popover !== presented {
            popover = presented
            touchesBeside = 0
        }
        touchesBeside += 1
        lastTouchTime = now
    }

    /// Takes the popover down once it stayed for `dismissalSeconds` after the last of the touches beside it. Asked by the
    /// monitor once a second.
    ///
    /// - Returns: The popover's name when it was taken down.
    func dismissLeftover(in window: UIWindow, now: TimeInterval) -> String? {
        guard touchesBeside >= Self.touchesBeforeDismissal, now - lastTouchTime >= Self.dismissalSeconds else { return nil }
        touchesBeside = 0
        guard let popover, Self.topPopover(in: window) === popover else { return nil }
        popover.dismiss(animated: false)
        return String(describing: type(of: popover))
    }

    /// The popover on top of the window, one that is meant to close at a touch beside it.
    private static func topPopover(in window: UIWindow) -> UIViewController? {
        var presented = window.rootViewController?.presentedViewController
        while let next = presented?.presentedViewController { presented = next }
        // In a narrow window a popover shows as a sheet, which may rightly let touches through to the page.
        guard let presented, window.traitCollection.horizontalSizeClass == .regular,
              presented.modalPresentationStyle == .popover, !presented.isModalInPresentation,
              presented.popoverPresentationController?.passthroughViews?.isEmpty ?? true else { return nil }
        return presented
    }
}
#endif
