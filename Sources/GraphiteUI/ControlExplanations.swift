/**
 * File: ControlExplanations.swift
 * -------------------------------
 * Layer: UI
 * Description: Shows what a button does while a finger holds it, on the iPhone and the iPad: the buttons that explain
 *              themselves (`explained(_:)`, `explain(_:with:)`), a long press on one of them that shows its bubble
 *              and keeps the button from being pressed, a finger that slides on to the next button's bubble, and the
 *              bubble that stays a moment after the finger lifts.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if canImport(UIKit)
import UIKit
import SwiftUI
import GraphiteCore

/// The buttons that explain themselves and the one bubble on the screen. A SwiftUI button is found through a marker view
/// behind it, by a long press on its window; a UIKit button (the keyboard's bar) gets the long press itself.
@MainActor
final class ControlExplanations: NSObject {
    static let shared = ControlExplanations()

    /// How long a finger holds before the bubble shows: the system's long press.
    static let pressSeconds: TimeInterval = 0.5
    /// How long the bubble stays after the finger lifts, to finish reading it.
    static let lingerSeconds: TimeInterval = 2.5
    /// The clock that times the linger.
    var clock: any ApplicationClock = LiveApplicationClock()

    /// Off in a process that hosts tests, so a held finger in another test presses its button.
    var isEnabled: Bool
    /// The explanation on the screen, if any, and the button it is about.
    private(set) var shownExplanation: ControlExplanation?
    private(set) weak var shownView: UIView?
    private(set) var bubble: ControlExplanationBubble?

    private struct Entry {
        weak var view: UIView?
        var explanation: ControlExplanation
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    private let windowsWithRecognizer = NSHashTable<UIWindow>.weakObjects()
    private var lingerTask: Task<Void, Never>?
    private var dismissRecognizer: InteractionHintDismissRecognizer?
    private weak var dismissRecognizerWindow: UIWindow?
    private var haptics: HapticPlayer?
    /// The finger of the long press under way, whose other gestures the bubble cancels.
    private weak var pressTouch: UITouch?

    private override init() {
        isEnabled = LaunchMode(arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment) == .normal
        super.init()
    }

    // MARK: The buttons that explain themselves

    /// Records `view` (a SwiftUI button's marker) as explaining itself.
    func register(_ view: UIView, explanation: ControlExplanation) {
        entries[ObjectIdentifier(view)] = Entry(view: view, explanation: explanation)
    }

    func unregister(_ view: UIView) {
        entries.removeValue(forKey: ObjectIdentifier(view))
    }

    /// A UIKit button explains itself: its VoiceOver hint, its pointer's tooltip, and its bubble on a long press. A button
    /// whose long press opens a menu keeps the menu.
    func explain(_ control: UIControl, with explanation: ControlExplanation) {
        register(control, explanation: explanation)
        control.accessibilityHint = explanation.detail
        control.toolTip = explanation.helpText
        guard !(control.gestureRecognizers ?? []).contains(where: { recognizer in recognizer is ControlExplanationPressRecognizer }) else { return }
        control.addGestureRecognizer(makeRecognizer())
    }

    /// One long press for every SwiftUI button of a window.
    func installRecognizer(on window: UIWindow) {
        guard !windowsWithRecognizer.contains(window) else { return }
        windowsWithRecognizer.add(window)
        window.addGestureRecognizer(makeRecognizer())
    }

    private func makeRecognizer() -> ControlExplanationPressRecognizer {
        let recognizer = ControlExplanationPressRecognizer(target: self, action: #selector(pressChanged(_:)))
        recognizer.minimumPressDuration = Self.pressSeconds
        // Once the bubble shows, the button under the finger gets no touch-up: letting go does not press it.
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = self
        return recognizer
    }

    /// The button that explains itself at `point` of `window`, the smallest when several hold it, and only one the finger
    /// can reach there: not hidden, not under a sheet or a menu, and not one whose own long press opens a menu.
    func explainedView(at point: CGPoint, in window: UIWindow) -> (view: UIView, explanation: ControlExplanation)? {
        let hitView = window.hitTest(point, with: nil)
        var found: (view: UIView, explanation: ControlExplanation, area: CGFloat)?
        for (key, entry) in entries {
            guard let view = entry.view else {
                entries.removeValue(forKey: key)
                continue
            }
            guard view.window === window, Self.isShown(view), !Self.opensMenuOnLongPress(view) else { continue }
            let frame = view.convert(view.bounds, to: window)
            guard frame.contains(point), let hitView, hitView.isDescendant(of: view) || view.isDescendant(of: hitView) else { continue }
            let area = frame.width * frame.height
            if found.map({ $0.area > area }) ?? true { found = (view, entry.explanation, area) }
        }
        return found.map { ($0.view, $0.explanation) }
    }

    private static func isShown(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let shown = current {
            if shown.isHidden || shown.alpha < 0.01 { return false }
            current = shown.superview
        }
        return true
    }

    private static func opensMenuOnLongPress(_ view: UIView) -> Bool {
        (view as? UIButton)?.menu != nil
    }

    // MARK: The long press

    @objc private func pressChanged(_ recognizer: UILongPressGestureRecognizer) {
        guard let window = (recognizer.view as? UIWindow) ?? recognizer.view?.window else { return }
        let point = recognizer.location(in: window)
        switch recognizer.state {
        case .began:
            lingerTask?.cancel()
            removeDismissRecognizer()
            cancelOtherGestures(except: recognizer)
            if let found = explainedView(at: point, in: window) { show(found.explanation, for: found.view, in: window, at: point) }
        case .changed:
            // Sliding on to another button explains that one, as the system's large content viewer does.
            if let found = explainedView(at: point, in: window), found.view !== shownView {
                show(found.explanation, for: found.view, in: window, at: point)
            }
        case .ended, .cancelled, .failed:
            lingerThenDismiss(in: window)
        default:
            break
        }
    }

    /// The button's own press is cancelled, so letting go does not press it: SwiftUI's buttons follow a touch with gesture
    /// recognizers of their own, which a touch cancelled in the view does not stop (seen 2026-12-19: the book still
    /// switched the note to Reading when the finger lifted). Turning off and on each other recognizer that follows the
    /// finger ends what it follows.
    private func cancelOtherGestures(except own: UIGestureRecognizer) {
        for recognizer in pressTouch?.gestureRecognizers ?? [] where recognizer !== own && recognizer.isEnabled
            && !(recognizer is ControlExplanationPressRecognizer) {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    /// Shows `explanation` beside `view`, moving the bubble already shown.
    func show(_ explanation: ControlExplanation, for view: UIView, in window: UIWindow, at point: CGPoint? = nil) {
        let isNew = bubble == nil
        let shown = bubble ?? ControlExplanationBubble()
        if shown.superview !== window { window.addSubview(shown) } else { window.bringSubviewToFront(shown) }
        let anchor = view.convert(view.bounds, to: window)
        shown.show(explanation, anchor: anchor, safeArea: window.bounds.inset(by: window.safeAreaInsets))
        bubble = shown
        shownExplanation = explanation
        shownView = view
        if haptics == nil || isNew { haptics = HapticPlayer(view: window, currentSeconds: { CACurrentMediaTime() }) }
        haptics?.play(.selection, at: point ?? CGPoint(x: anchor.midX, y: anchor.midY))
        if isNew {
            shown.alpha = 0
            if GraphiteMotion.animation(for: .surface) != nil { shown.transform = CGAffineTransform(scaleX: 0.94, y: 0.94) }
            animate({ shown.alpha = 1; shown.transform = .identity }, role: .surface)
        }
        UIAccessibility.post(notification: .announcement, argument: shown.announcement)
    }

    private func lingerThenDismiss(in window: UIWindow) {
        guard bubble != nil else { return }
        // The next touch anywhere takes the bubble away, and reaches what it touched.
        let recognizer = InteractionHintDismissRecognizer { [weak self] in self?.dismiss() }
        window.addGestureRecognizer(recognizer)
        dismissRecognizer = recognizer
        dismissRecognizerWindow = window
        lingerTask?.cancel()
        lingerTask = Task { [weak self, clock] in
            try? await clock.sleep(for: .seconds(Self.lingerSeconds)) // cancelled when a new bubble or a touch dismissed it first: nothing left to do
            if !Task.isCancelled { self?.dismiss() }
        }
    }

    /// Takes the bubble away.
    func dismiss() {
        lingerTask?.cancel()
        lingerTask = nil
        removeDismissRecognizer()
        guard let leaving = bubble else { return }
        bubble = nil
        shownExplanation = nil
        shownView = nil
        animate({ leaving.alpha = 0 }, role: .control, completion: { leaving.removeFromSuperview() })
    }

    private func removeDismissRecognizer() {
        if let dismissRecognizer { dismissRecognizerWindow?.removeGestureRecognizer(dismissRecognizer) }
        dismissRecognizer = nil
        dismissRecognizerWindow = nil
    }

    private func animate(_ changes: @escaping () -> Void, role: MotionRole, completion: (() -> Void)? = nil) {
        guard let animation = GraphiteMotion.animation(for: role) else {
            changes()
            completion?()
            return
        }
        UIView.animate(animation, changes: changes, completion: completion)
    }
}

extension ControlExplanations: UIGestureRecognizerDelegate {
    /// Only a touch that lands on a button that explains itself starts the long press; any other (text, a page, a list)
    /// never meets it. At the accessibility text sizes the system's large content viewer has the long press instead.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard isEnabled, !UILargeContentViewerInteraction.isEnabled,
              let window = (gestureRecognizer.view as? UIWindow) ?? gestureRecognizer.view?.window,
              explainedView(at: touch.location(in: window), in: window) != nil else { return false }
        pressTouch = touch
        return true
    }

    /// Held alongside the button's own recognizers, which it then cancels (`cancelOtherGestures`).
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

/// The long press that explains a button: its own class, so a button gets one only once.
final class ControlExplanationPressRecognizer: UILongPressGestureRecognizer {}

/// A view behind a SwiftUI button that says where the button is and what it does. It takes no touch.
struct ControlExplanationMarker: UIViewRepresentable {
    let explanation: ControlExplanation

    func makeUIView(context: Context) -> ControlExplanationMarkerView {
        let view = ControlExplanationMarkerView()
        view.explanation = explanation
        return view
    }

    func updateUIView(_ view: ControlExplanationMarkerView, context: Context) {
        view.explanation = explanation
    }

    static func dismantleUIView(_ view: ControlExplanationMarkerView, coordinator: ()) {
        ControlExplanations.shared.unregister(view)
    }
}

final class ControlExplanationMarkerView: UIView {
    var explanation: ControlExplanation? {
        didSet { if explanation != oldValue { registerIfShown() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("ControlExplanationMarkerView is made in code") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        registerIfShown()
    }

    private func registerIfShown() {
        guard let window, let explanation else { return ControlExplanations.shared.unregister(self) }
        ControlExplanations.shared.register(self, explanation: explanation)
        ControlExplanations.shared.installRecognizer(on: window)
    }
}
#endif
