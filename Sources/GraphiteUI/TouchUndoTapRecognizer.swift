/**
 * File: TouchUndoTapRecognizer.swift
 * ----------------------------------
 * Layer: UI
 * Description: The recognizer of a two-finger or three-finger tap on a PDF or a drawing, and what it is installed
 *              with: the pane's history it undoes and redoes, the finger stroke it takes back, and the banner it shows.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Recognizes fingers tapping together (`TouchUndoTapRule`) when the last one lifts, and gives
/// up as soon as they move, pinch, last too long, or are the hand writing with the Pencil. It never delays,
/// cancels or prevents a touch or another recognizer: the page's scrolling, zooming and
/// drawing go on as if it were not there, and it fails whenever they take the touches.
final class TouchUndoTapRecognizer: UIGestureRecognizer {
    /// Whether the setting is on, asked as the first finger lands.
    var isTurnedOn: @MainActor () -> Bool = { TouchUndoPreference.isOn(takesApplePencil: PageWritingInput.current.takesApplePencil) }
    /// Whether fingers are the hand writing with Apple Pencil (`TouchUndoTapRule.isWritingHand`), asked as each
    /// finger lands and lifts.
    var isWritingHand: @MainActor () -> Bool = {
        let now = PencilActivity.now
        return TouchUndoTapRule.isWritingHand(isPencilTouching: PencilActivity.isPencilTouching(at: now), isPalmRejectionOn: PalmRejectionPreference.isOn(),
                                              isPencilActive: PencilActivity.isActive(at: now))
    }
    /// Whether the page is scrolling, gliding or zooming, asked as the first finger lands.
    var isPageMoving: @MainActor () -> Bool = { false }
    /// Told how many fingers are down each time one lands, while they can still be a tap.
    var fingersDidLand: @MainActor (Int) -> Void = { _ in }
    /// The step the fingers asked for, once recognized.
    private(set) var recognizedCommand: TouchUndoCommand?
    private var tracker = FingerTapTracker<ObjectIdentifier>()

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        // Fingers only: the Pencil writes, and a trackpad's clicks are not taps on the page.
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else { return }
        if tracker.fingerCountDown == 0, !isTurnedOn() {
            state = .failed
            return
        }
        let isHandWriting = isWritingHand(), isMoving = isPageMoving()
        for touch in touches {
            tracker.fingerDidLand(ObjectIdentifier(touch), at: touch.location(in: nil), seconds: touch.timestamp,
                                  isWritingHand: isHandWriting, isPageMoving: isMoving)
        }
        guard tracker.couldStillBeATap else {
            state = .failed
            return
        }
        fingersDidLand(tracker.fingerCountDown)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else { return }
        for touch in touches { tracker.fingerDidMove(ObjectIdentifier(touch), to: touch.location(in: nil)) }
        if !tracker.couldStillBeATap { state = .failed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else { return }
        let isHandWriting = isWritingHand()
        for touch in touches {
            tracker.fingerDidLift(ObjectIdentifier(touch), at: touch.location(in: nil), seconds: touch.timestamp, isWritingHand: isHandWriting)
        }
        guard tracker.hasEnded else {
            if !tracker.couldStillBeATap { state = .failed }
            return
        }
        guard let observation = tracker.observation, let command = TouchUndoTapRule.command(for: observation) else {
            state = .failed
            return
        }
        recognizedCommand = command
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    override func reset() {
        super.reset()
        tracker = FingerTapTracker()
        recognizedCommand = nil
    }
}

/// A two-finger tap undoes and a three-finger tap redoes in one pane's history: a PDF's or a
/// notebook's, or a drawing's. The steps are the toolbar's own (`UndoAvailability`), and a
/// banner names each one. A redo waits for iPadOS's three-finger double tap (`TouchUndoRedoHold`).
@MainActor
final class TouchUndoTaps: NSObject {
    let recognizer: TouchUndoTapRecognizer
    private weak var paneView: UIView?
    private let history: @MainActor () -> UndoAvailability?
    private let secondFingerDidLand: @MainActor () -> Void
    private var redoHold = TouchUndoRedoHold()
    /// When the page last scrolled or zoomed. A scroll view stops a glide as fingers land,
    /// before this recognizer asks whether it moves, so a glide just stopped counts as moving.
    private var lastScrollSeconds: TimeInterval = -.infinity
    /// How long after the page last moved fingers landing are taken to stop it, in seconds.
    static let stillnessSeconds: TimeInterval = 0.1

    /// Adds the taps to a pane's view; nil where they are not offered, on a phone, which keeps shake to undo.
    ///
    /// - Parameters:
    ///   - history: The pane's history, asked at each tap.
    ///   - isPageMoving: Whether the pane is scrolling, gliding or zooming: fingers landing then stop it.
    ///   - secondFingerDidLand: With finger drawing, the first finger has begun a stroke; the owner takes it back.
    static func install(in paneView: UIView, history: @escaping @MainActor () -> UndoAvailability?,
                        isPageMoving: @escaping @MainActor () -> Bool,
                        secondFingerDidLand: @escaping @MainActor () -> Void) -> TouchUndoTaps? {
        guard PageWritingInput.current.takesApplePencil else { return nil }
        return TouchUndoTaps(paneView: paneView, history: history, isPageMoving: isPageMoving, secondFingerDidLand: secondFingerDidLand)
    }

    init(paneView: UIView, history: @escaping @MainActor () -> UndoAvailability?, isPageMoving: @escaping @MainActor () -> Bool,
         secondFingerDidLand: @escaping @MainActor () -> Void) {
        self.paneView = paneView
        self.history = history
        self.secondFingerDidLand = secondFingerDidLand
        recognizer = TouchUndoTapRecognizer(target: nil, action: nil)
        super.init()
        recognizer.addTarget(self, action: #selector(tapWasRecognized(_:)))
        recognizer.isPageMoving = { [weak self] in
            guard let self else { return false }
            return isPageMoving() || Self.now - self.lastScrollSeconds < Self.stillnessSeconds
        }
        recognizer.fingersDidLand = { [weak self] fingerCount in self?.fingersDidLand(count: fingerCount) }
        paneView.addGestureRecognizer(recognizer)
    }

    /// The page scrolled or zoomed.
    func pageDidScroll() {
        lastScrollSeconds = Self.now
    }

    /// Whether a scroll view is being dragged, gliding or zooming.
    static func isMoving(_ scrollView: UIScrollView) -> Bool {
        scrollView.isDragging || scrollView.isDecelerating || scrollView.isZooming || scrollView.isZoomBouncing
    }

    func stop() {
        Self.cancelPreviousPerformRequests(withTarget: self, selector: #selector(redoWaitDidEnd), object: nil)
        paneView?.removeGestureRecognizer(recognizer)
    }

    /// Fingers landing while a redo waits take it back: they may be the second tap of iPadOS's
    /// three-finger double tap, which undoes.
    private func fingersDidLand(count fingerCount: Int) {
        if redoHold.isHolding {
            redoHold.fingersDidLand(atSeconds: Self.now)
            Self.cancelPreviousPerformRequests(withTarget: self, selector: #selector(redoWaitDidEnd), object: nil)
        }
        if fingerCount == 2 { secondFingerDidLand() }
    }

    @objc private func tapWasRecognized(_ tapRecognizer: TouchUndoTapRecognizer) {
        guard tapRecognizer.state == .ended, let command = tapRecognizer.recognizedCommand else { return }
        switch command {
        case .undo:
            takeStep(.undo)
        case .redo:
            guard redoHold.threeFingerTapDidEnd(atSeconds: Self.now) else { return }
            // A run loop timer, as a double tap's own recognizer waits for its second tap; taken back by fingers landing.
            perform(#selector(redoWaitDidEnd), with: nil, afterDelay: TouchUndoRedoHold.waitSeconds)
        }
    }

    @objc private func redoWaitDidEnd() {
        guard redoHold.waitDidEnd(atSeconds: Self.now) else { return }
        takeStep(.redo)
    }

    /// Takes the step in the pane's history, as its toolbar button would, and names it.
    private func takeStep(_ command: TouchUndoCommand) {
        guard let availability = history(), let paneView else { return }
        availability.refresh()
        let canStep = command == .undo ? availability.canUndo : availability.canRedo
        let actionName = command == .undo ? availability.undoActionName : availability.redoActionName
        if canStep {
            if command == .undo { availability.undo() } else { availability.redo() }
        }
        let title = canStep ? command.title(actionName: actionName) : command.nothingToDoTitle
        TouchUndoBanner.show(title, symbolName: command.symbolName, over: paneView)
    }

    /// The clock of touch timestamps, in seconds.
    private static var now: TimeInterval { PencilActivity.now }
}
#endif
