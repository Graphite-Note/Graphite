/**
 * File: InteractionHintTriggers.swift
 * -----------------------------------
 * Layer: UI
 * Description: The moments that ask for a hint: Apple Pencil resting above a note or a PDF page, a PDF page shown to
 *              a person who has used the Pencil, a pointer passing a link, a hardware keyboard attached. Each only
 *              asks; `InteractionHints` decides.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass
import GameController

/// Follows Apple Pencil over one view: where it hovers, and whether it touches. It asks for
/// `hint` when the Pencil has hovered still above the view for `InteractionHintRestDetector.restSeconds`.
/// It never recognizes a touch, never delays or cancels one, so it changes nothing about writing.
@MainActor
final class InteractionHintPencilWatcher: NSObject {
    private weak var view: UIView?
    private let hint: InteractionHint
    /// Whether the hint still applies where the Pencil rests (a PDF already being written on has no use for it).
    private let appliesNow: () -> Bool
    /// The note's Pencil gestures, for the hint's sentence; nil teaches nothing, as when the note takes no drawing.
    private let pencilActions: () -> InteractionHintPencilActions?
    private var restDetector = InteractionHintRestDetector()
    private var restTimer: Task<Void, Never>?

    /// - Parameters:
    ///   - view: The note's text view or the PDF's view.
    ///   - hint: What resting asks for.
    ///   - appliesNow: Asked when the Pencil has rested.
    ///   - pencilActions: The Pencil's gestures on this view, nil when there is none to teach.
    init(view: UIView, hint: InteractionHint, appliesNow: @escaping () -> Bool = { true },
         pencilActions: @escaping () -> InteractionHintPencilActions? = { InteractionHints.currentPencilActions }) {
        self.view = view
        self.hint = hint
        self.appliesNow = appliesNow
        self.pencilActions = pencilActions
        super.init()
        let hover = InteractionHintHoverRecognizer(target: self, action: #selector(hoverDidChange(_:)))
        view.addGestureRecognizer(hover)
        view.addGestureRecognizer(InteractionHintPencilTouchRecognizer())
    }

    @objc private func hoverDidChange(_ recognizer: InteractionHintHoverRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            // A trackpad's pointer hovers at no height; only the Pencil does.
            guard recognizer.zOffset > 0, let view else { return stopWaiting() }
            InteractionHints.shared.coordinator.pencilWasSeen()
            guard restDetector.hover(to: recognizer.location(in: view)) else { return }
            restTimer?.cancel()
            let point = recognizer.location(in: nil)
            restTimer = Task { [weak self] in
                try? await InteractionHints.shared.clock.sleep(for: .seconds(InteractionHintRestDetector.restSeconds))
                if !Task.isCancelled { self?.pencilDidRest(atWindowPoint: point) }
            }
        default:
            stopWaiting()
        }
    }

    private func stopWaiting() {
        restTimer?.cancel()
        restTimer = nil
        restDetector.reset()
    }

    private func pencilDidRest(atWindowPoint point: CGPoint) {
        guard let view, let window = view.window, appliesNow(), let actions = pencilActions() else { return }
        // A line's height around the point: the card goes beside it, the line stays readable.
        let line = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
        InteractionHints.shared.show(hint, pencilActions: actions, anchor: line, in: window)
    }
}

extension InteractionHintPencilWatcher {
    /// The watcher of a note's text view: the Pencil resting above it asks for the hint about drawing at that line, when the
    /// note takes a drawing from the Pencil's gestures (`drawsOnPencilGesture`) and the system does not ignore them. Nil on an
    /// iPhone, which no Pencil writes on.
    static func watchingNote(_ textView: UIView, drawsOnPencilGesture: @escaping () -> Bool) -> InteractionHintPencilWatcher? {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return nil }
        return InteractionHintPencilWatcher(view: textView, hint: .pencilDrawsHere, pencilActions: {
            let actions = InteractionHints.currentPencilActions
            return drawsOnPencilGesture() && actions.hasGesture ? actions : nil
        })
    }
}

/// A hover over a view that competes with no other hover or pointer handling.
final class InteractionHintHoverRecognizer: UIHoverGestureRecognizer {
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// Tells the hints' rules when Apple Pencil touches a view and lifts from it: the hint waits for
/// the stroke, and a moment after it. It never recognizes.
final class InteractionHintPencilTouchRecognizer: UIGestureRecognizer {
    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        InteractionHints.shared.coordinator.pencilDidTouch()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        InteractionHints.shared.coordinator.pencilDidLift()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        InteractionHints.shared.coordinator.pencilDidLift()
    }
}

/// A PDF's hint: the Pencil writes on the page at once, even in Reading. It asks when the PDF
/// is shown to a person whose Pencil has been seen, and when the Pencil rests above a page.
@MainActor
final class InteractionHintPDFWatcher {
    /// How long a shown PDF settles before it is hinted at.
    static let settlingSeconds: TimeInterval = 1
    private let pencilWatcher: InteractionHintPencilWatcher
    private let arrival: InteractionHintWindowArrivalView
    /// The wait after the PDF reached a window and what follows it; a test awaits it.
    private(set) var arrivalCheck: Task<Void, Never>?

    /// The PDF is closing: the wait for its hint ends with it.
    func stop() { arrivalCheck?.cancel() }

    /// The watcher of a PDF's view, or nil where there is no hint to give: on a phone, and in a PDF embedded in a note.
    /// - Parameter isReading: True while the PDF is read; a PDF being written on needs no hint.
    static func watching(_ view: UIView, isEmbedded: Bool, isReading: @escaping () -> Bool) -> InteractionHintPDFWatcher? {
        guard !isEmbedded, UIDevice.current.userInterfaceIdiom == .pad else { return nil }
        return InteractionHintPDFWatcher(view: view, isReading: isReading)
    }

    private init(view: UIView, isReading: @escaping () -> Bool) {
        pencilWatcher = InteractionHintPencilWatcher(view: view, hint: .pencilWritesOnPages, appliesNow: isReading,
                                                     pencilActions: { InteractionHintPencilActions(doubleTapStartsDrawing: true, squeezeStartsDrawing: false) })
        arrival = InteractionHintWindowArrivalView()
        view.addSubview(arrival)
        arrival.windowDidArrive = { [weak self, weak view] in
            self?.arrivalCheck = Task {
                try? await InteractionHints.shared.clock.sleep(for: .seconds(Self.settlingSeconds))
                guard !Task.isCancelled, let view, let window = view.window, isReading(), InteractionHints.shared.coordinator.hasSeenPencil else { return }
                InteractionHints.shared.show(.pencilWritesOnPages, anchor: nil, in: window)
            }
        }
    }
}

/// A view with no size that says when its parent reaches a window.
final class InteractionHintWindowArrivalView: UIView {
    var windowDidArrive: (@MainActor () -> Void)?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isHidden = true
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("InteractionHintWindowArrivalView is made in code") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { windowDidArrive?() }
    }
}

/// The note's pointer over links: a pointer that passed a link without resting asks for the hint
/// about resting, one that rested long enough to see the card never needs it.
@MainActor
final class InteractionHintLinkWatcher {
    private var passOver = InteractionHintLinkPassOver()

    /// The hover of the note's text view moved. `linkFrame` is the link under it, in window coordinates, nil away from links.
    func hoverMoved(_ recognizer: UIHoverGestureRecognizer, overLinkAt linkFrame: CGRect?, isCardShown: Bool, in window: UIWindow?) {
        // Apple Pencil hovering is the other hint's; a pointer hovers at no height.
        guard recognizer.zOffset == 0 else { return }
        switch recognizer.state {
        case .began, .changed: handle(passOver.pointerMoved(overLinkAt: linkFrame, isCardShown: isCardShown), in: window)
        default: handle(passOver.pointerLeftLink(), in: window)
        }
    }

    private func handle(_ outcome: InteractionHintLinkPassOver.Outcome?, in window: UIWindow?) {
        switch outcome {
        case .passedOver(let frame)?:
            guard let window else { return }
            InteractionHints.shared.show(.pointerPreviewsLinks, anchor: frame, in: window)
        case .sawPreview?: InteractionHints.shared.coordinator.didLearn(.pointerPreviewsLinks)
        case nil: break
        }
    }
}

/// A hardware keyboard attached, now or later: the hint about ⌘ shows once the window is quiet.
@MainActor
final class InteractionHintKeyboardWatcher {
    /// How long after attaching, and between the tries while the person types or writes, in seconds.
    static let firstDelaySeconds: TimeInterval = 2
    static let retryDelaySeconds: TimeInterval = 3
    static let maximumTries = 4

    private var connectWatch: Task<Void, Never>?
    private var attempts: Task<Void, Never>?

    /// A keyboard already attached counts as attached now.
    func start() {
        guard connectWatch == nil else { return }
        connectWatch = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .GCKeyboardDidConnect) { self?.keyboardAttached() }
        }
        if GCKeyboard.coalesced != nil { keyboardAttached() }
    }

    private func keyboardAttached() {
        attempts?.cancel()
        attempts = Task {
            let hints = InteractionHints.shared
            var delay = Self.firstDelaySeconds
            for _ in 1...Self.maximumTries {
                try? await hints.clock.sleep(for: .seconds(delay))
                guard !Task.isCancelled, GCKeyboard.coalesced != nil, hints.coordinator.isPending(.keyboardShortcuts) else { return }
                if let window = InteractionHints.frontWindow, hints.show(.keyboardShortcuts, anchor: nil, in: window) { return }
                // Not now: the person is typing or writing, or a screen is over the window. Later, a few times, then not this time.
                delay = Self.retryDelaySeconds
            }
        }
    }
}
#endif
