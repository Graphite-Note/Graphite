/**
 * File: InteractionHintPresenter.swift
 * ------------------------------------
 * Layer: UI
 * Description: Shows the iPad's hints: asks the rules (`InteractionHintCoordinator`), puts the card in the window
 *              beside the point it is about, moves it in with Graphite's surface spring (a fade under Reduce
 *              Motion), says it to VoiceOver, and takes it away on the first touch, a key, Got it, or after a while.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

@MainActor
final class InteractionHints {
    static let shared = InteractionHints()

    /// How long a hint stays when nothing touches the screen; VoiceOver's own is not timed.
    static let visibleSeconds: TimeInterval = 12

    private(set) var coordinator: InteractionHintCoordinator
    /// Times what waits: the Pencil's rest, the PDF's settling, the card's stay.
    private(set) var clock: any ApplicationClock = LiveApplicationClock()
    /// Off in a process that hosts tests, so a hint never covers what another test touches.
    var isEnabled: Bool
    private(set) var presentedHint: InteractionHint?
    private(set) var card: InteractionHintCardView?
    private weak var dismissRecognizerWindow: UIWindow?
    private var dismissRecognizer: InteractionHintDismissRecognizer?
    private var dismissTimer: Task<Void, Never>?
    private var typingWatches: [Task<Void, Never>] = []
    /// Asks for the hint about ⌘ when a hardware keyboard is, or gets, attached (`watchHardwareKeyboard`).
    private(set) var keyboardWatcher: InteractionHintKeyboardWatcher?

    private init() {
        coordinator = InteractionHintCoordinator(isIPad: UIDevice.current.userInterfaceIdiom == .pad, clock: LiveApplicationClock())
        isEnabled = LaunchMode(arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment) == .normal
        watchTyping()
    }

    /// A test's own rules and preferences.
    func use(coordinator: InteractionHintCoordinator, clock: any ApplicationClock = LiveApplicationClock(), isEnabled: Bool = true) {
        removeCard()
        self.coordinator = coordinator
        self.clock = clock
        self.isEnabled = isEnabled
    }

    /// Shows `hint` if the rules allow it: in `window`, beside `anchor` (window coordinates, the
    /// point or line it is about) or, with no anchor, at the window's bottom edge. False when the
    /// rules, a screen presented over the window, or a hint already shown say no.
    @discardableResult
    func show(_ hint: InteractionHint, pencilActions: InteractionHintPencilActions? = nil, anchor: CGRect?, in window: UIWindow) -> Bool {
        guard isEnabled, card == nil, window.rootViewController?.presentedViewController == nil, !GettingStartedTour.isRunning,
              coordinator.canShow(hint) else { return false }
        let hintCard = InteractionHintCardView(title: hint.title, message: hint.message(pencilActions: pencilActions ?? Self.currentPencilActions),
                                               onGotIt: { [weak self] in self?.dismiss() })
        let container = window.bounds
        let width = InteractionHintPlacement.width(in: container)
        let size = CGSize(width: width, height: hintCard.height(atWidth: width))
        let frame = anchor.map { InteractionHintPlacement.frame(for: size, anchor: $0, in: container) }
            ?? InteractionHintPlacement.bottomFrame(for: size, in: container, bottomInset: window.safeAreaInsets.bottom)
        hintCard.frame = frame
        hintCard.layoutIfNeeded()
        hintCard.alpha = 0
        let isMoving = GraphiteMotion.animation(for: .surface) != nil
        if isMoving { hintCard.transform = CGAffineTransform(scaleX: 0.94, y: 0.94) }
        window.addSubview(hintCard)
        card = hintCard
        presentedHint = hint
        coordinator.didShow(hint)
        let recognizer = InteractionHintDismissRecognizer { [weak self] in self?.dismiss() }
        window.addGestureRecognizer(recognizer)
        dismissRecognizer = recognizer
        dismissRecognizerWindow = window
        animate({ hintCard.alpha = 1; hintCard.transform = .identity }, role: .surface)
        UIAccessibility.post(notification: .announcement, argument: hintCard.announcement)
        if !UIAccessibility.isVoiceOverRunning {
            dismissTimer = Task { [weak self] in
                guard let self else { return }
                try? await clock.sleep(for: .seconds(Self.visibleSeconds))
                if !Task.isCancelled { dismiss() }
            }
        }
        return true
    }

    /// Takes the card away: Got it, a touch, a key, or its time.
    func dismiss() {
        guard let leaving = card else { return }
        card = nil
        presentedHint = nil
        dismissTimer?.cancel()
        dismissTimer = nil
        if let dismissRecognizer { dismissRecognizerWindow?.removeGestureRecognizer(dismissRecognizer) }
        dismissRecognizer = nil
        animate({ leaving.alpha = 0 }, role: .control, completion: { leaving.removeFromSuperview() })
    }

    /// Takes the card away at once, with no motion.
    private func removeCard() {
        card?.removeFromSuperview()
        card = nil
        presentedHint = nil
        dismissTimer?.cancel()
        if let dismissRecognizer { dismissRecognizerWindow?.removeGestureRecognizer(dismissRecognizer) }
        dismissRecognizer = nil
    }

    /// What Apple Pencil does on a note now, from the system's settings.
    static var currentPencilActions: InteractionHintPencilActions {
        InteractionHintPencilActions(doubleTapStartsDrawing: UIPencilInteraction.preferredTapAction != .ignore,
                                     squeezeStartsDrawing: UIPencilInteraction.preferredSqueezeAction == .showContextualPalette)
    }

    /// The window in front, for hints about no point on a page.
    static var frontWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.keyWindow
    }

    private func animate(_ changes: @escaping () -> Void, role: MotionRole, completion: (() -> Void)? = nil) {
        guard let animation = GraphiteMotion.animation(for: role) else {
            changes()
            completion?()
            return
        }
        UIView.animate(animation, changes: changes, completion: completion)
    }

    /// A key typed into any text field or view ends a hint and keeps the next off a moment.
    private func watchTyping() {
        typingWatches = [UITextView.textDidChangeNotification, UITextField.textDidChangeNotification].map { name in
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name) {
                    self?.coordinator.typingDidHappen()
                    self?.dismiss()
                }
            }
        }
    }

    /// Starts once for the app: a hardware keyboard attached now or later asks for the hint about ⌘.
    /// Nothing starts in a process that hosts tests.
    func watchHardwareKeyboard() {
        guard isEnabled, keyboardWatcher == nil else { return }
        let watcher = InteractionHintKeyboardWatcher()
        keyboardWatcher = watcher
        watcher.start()
    }
}
#endif
