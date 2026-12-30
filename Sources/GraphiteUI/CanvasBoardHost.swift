/**
 * File: CanvasBoardHost.swift
 * ---------------------------
 * Layer: UI
 * Description: The canvas board with its touch handling on the iPad and the iPhone: panning, zooming, dragging,
 *              tapping and pressing cards; cards that come into view together shown a few a frame; a card lining up with
 *              another felt in the Apple Pencil Pro; the board's history reached by iPadOS's undo gestures. The Mac's
 *              board input is CanvasBoardMacInput.swift.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit

/// The board with its touch handling. The board is SwiftUI; the gestures are UIKit's,
/// on a view around it, because only they offer what an endless board needs: a
/// two-finger pan that also takes trackpad scrolling, a pinch that also takes the
/// trackpad's, and touches on the cards themselves, which SwiftUI would give to the
/// cards alone. A finger, a Pencil and a pointer all arrive through the same recognizers.
struct CanvasBoardHost: UIViewControllerRepresentable {
    let session: CanvasSession
    let environment: CanvasCardEnvironment

    func makeUIViewController(context: Context) -> CanvasBoardViewController {
        CanvasBoardViewController(session: session, board: board(in: context))
    }

    func updateUIViewController(_ controller: CanvasBoardViewController, context: Context) {
        controller.show(board(in: context), for: session)
    }

    static func dismantleUIViewController(_ controller: CanvasBoardViewController, coordinator: ()) {
        controller.letGoOfBoard()
    }

    /// The board fills what it is offered. Asked by SwiftUI instead, the hosting controller laid out every card for the answer.
    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: CanvasBoardViewController, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    /// The board with this view's whole environment, which a hosting controller of its
    /// own would not inherit: the accent, the text size, and the app's own values.
    private func board(in context: Context) -> AnyView {
        AnyView(CanvasBoardView(session: session, environment: environment).environment(\.self, context.environment))
    }
}

final class CanvasBoardViewController: UIViewController, UIGestureRecognizerDelegate {
    private(set) var session: CanvasSession
    private let hostingController: UIHostingController<AnyView>
    private let twoFingerPan = UIPanGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()
    private let drag = UIPanGestureRecognizer()
    private let tap = UITapGestureRecognizer()
    private let doubleTap = UITapGestureRecognizer()
    private let longPress = UILongPressGestureRecognizer()
    private var keyboardObserver: NSObjectProtocol?
    /// Follows a board that coasts after a pan on the phone, a frame at a time.
    private var glideLink: CADisplayLink?
    /// Shows the cards that wait, a few a frame (`CanvasSession.cardsWait`).
    private var waitingCardsLink: CADisplayLink?
    /// Whether the two-finger pan in progress is fingers on the screen, which coast, and not a trackpad's scrolling,
    /// which brings its own momentum.
    private var twoFingerPanUsesTouches = false

    /// How far a scroll with Command held must travel to double the magnification.
    private static let scrollDistancePerDoubling: CGFloat = 240
    /// Plays the board's moments where the finger or the Pencil is; a test gives a player that records.
    lazy var haptics = HapticPlayer(view: view, currentSeconds: { CACurrentMediaTime() })
    /// Whether the dragged card lines up with another, so the snap is felt once as it happens.
    private var snapFeel = AlignmentSnapFeel<CanvasSnapGuides>()
    /// Holds first responder for the board while it is written on, so iPadOS's undo gestures reach its history.
    let historyResponder = HistoryResponderView(frame: .zero)

    init(session: CanvasSession, board: AnyView) {
        self.session = session
        hostingController = UIHostingController(rootView: board)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        if let keyboardObserver { NotificationCenter.default.removeObserver(keyboardObserver) }
        glideLink?.invalidate()
        waitingCardsLink?.invalidate()
    }

    func show(_ board: AnyView, for session: CanvasSession) {
        self.session = session
        prepareSession()
        hostingController.rootView = board
    }

    /// Takes the cards out as the board leaves for good. SwiftUI drops them itself then, but it made every card once more
    /// for an update of the board that was still to come: about 70 ms of the main thread for forty cards on the iPad,
    /// while the next file opened.
    func letGoOfBoard() {
        hostingController.rootView = AnyView(EmptyView())
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        prepareSession()
        view.backgroundColor = .clear
        addChild(hostingController)
        hostingController.view.backgroundColor = .clear
        hostingController.view.frame = view.bounds
        hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // The board is the same size whatever the keyboard or the bars do; a card being
        // edited is brought above the keyboard by moving the board instead.
        hostingController.safeAreaRegions = []
        view.addSubview(hostingController.view)
        hostingController.didMove(toParent: self)
        historyResponder.history = { [weak self] in
            guard let session = self?.session, session.isWriting else { return nil }
            return session.undoManager
        }
        view.addSubview(historyResponder)

        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        // Trackpad and mouse-wheel scrolling arrive as a pan without touches.
        twoFingerPan.allowedScrollTypesMask = .all
        twoFingerPan.addTarget(self, action: #selector(handleTwoFingerPan))
        pinch.addTarget(self, action: #selector(handlePinch))
        drag.maximumNumberOfTouches = 1
        drag.addTarget(self, action: #selector(handleDrag))
        tap.addTarget(self, action: #selector(handleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.addTarget(self, action: #selector(handleDoubleTap))
        longPress.addTarget(self, action: #selector(handleLongPress))
        for recognizer in [twoFingerPan, pinch, drag, tap, doubleTap, longPress] as [UIGestureRecognizer] {
            recognizer.delegate = self
            // Buttons, links and players inside cards still get their touches.
            recognizer.cancelsTouchesInView = false
            view.addGestureRecognizer(recognizer)
        }
        keyboardObserver = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] notification in
            let keyboardFrame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated { self?.revealEditedCard(aboveKeyboardWithScreenFrame: keyboardFrame) }
        }
    }

    private func prepareSession() {
        session.glidesPans = true
        session.cardsWait = { [weak self] in self?.startShowingWaitingCards() != nil }
        // Another board may have been put away while its cards were still coming.
        if session.areCardsWaiting { startShowingWaitingCards() }
    }

    // MARK: Cards that wait

    private func startShowingWaitingCards() {
        guard waitingCardsLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(showWaitingCards(_:)))
        link.add(to: .main, forMode: .common)
        waitingCardsLink = link
    }

    @objc private func showWaitingCards(_ link: CADisplayLink) {
        guard !session.showWaitingCards() else { return }
        link.invalidate()
        waitingCardsLink = nil
    }

    // MARK: Gestures

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .ended, twoFingerPanUsesTouches {
            let velocity = recognizer.velocity(in: view)
            if session.endPanGlide(velocity: CGSize(width: velocity.x, height: velocity.y), isReduceMotionOn: UIAccessibility.isReduceMotionEnabled) {
                startFollowingGlide()
            }
            return
        }
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        if recognizer.state == .began {
            session.stopViewportAnimation()
            twoFingerPanUsesTouches = recognizer.numberOfTouches > 0
            if twoFingerPanUsesTouches { session.beginPanGlide() }
        }
        let translation = recognizer.translation(in: view)
        recognizer.setTranslation(.zero, in: view)
        if recognizer.numberOfTouches == 0, recognizer.modifierFlags.contains(.command) {
            // Command and scroll zooms, as Obsidian's Ctrl or Cmd and scroll does.
            session.stopPanGlide()
            var viewport = session.viewport
            viewport.zoom(by: pow(2, translation.y / Self.scrollDistancePerDoubling), around: recognizer.location(in: view))
            session.viewport = viewport
            return
        }
        session.panBoard(byViewTranslation: CGSize(width: translation.x, height: translation.y))
    }

    /// Moves a board that coasts on by one frame at a time until it stops.
    private func startFollowingGlide() {
        guard glideLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(followGlide(_:)))
        link.add(to: .main, forMode: .common)
        glideLink = link
    }

    @objc private func followGlide(_ link: CADisplayLink) {
        if !session.advancePanGlide(by: link.targetTimestamp - link.timestamp) {
            link.invalidate()
            glideLink = nil
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            if recognizer.state == .began { session.beginPinch() }
            session.continuePinch(by: recognizer.scale, around: recognizer.location(in: view))
            recognizer.scale = 1
        case .ended, .cancelled, .failed:
            session.endPinch()
        default:
            break
        }
    }

    @objc private func handleDrag(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: view)
        let location = recognizer.location(in: view)
        switch recognizer.state {
        case .began:
            // A pan is recognized only once the finger has moved; what it meant to grab is
            // where it first touched.
            session.beginDrag(atViewPoint: CGPoint(x: location.x - translation.x, y: location.y - translation.y))
            snapFeel = AlignmentSnapFeel()
            haptics.prepare(for: .alignment)
            session.continueDrag(translation: CGSize(width: translation.x, height: translation.y), atViewPoint: location)
            playSnap(at: location)
            claimHistoryResponder()
        case .changed:
            session.continueDrag(translation: CGSize(width: translation.x, height: translation.y), atViewPoint: location)
            playSnap(at: location)
        case .ended:
            let velocity = recognizer.velocity(in: view)
            session.endDrag(velocity: CGSize(width: velocity.x, height: velocity.y))
            if session.isGlidingPan { startFollowingGlide() }
        case .cancelled, .failed:
            session.endDrag(isCancelled: true)
        default:
            break
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        session.tap(atViewPoint: recognizer.location(in: view), extendsSelection: recognizer.modifierFlags.contains(.shift))
        claimHistoryResponder()
    }

    /// A moved or resized card that has just lined up with another card's edge or middle is felt,
    /// in the Apple Pencil Pro on an iPad. The phone's board had no snap haptic and keeps none.
    private func playSnap(at location: CGPoint) {
        let guides = session.snapGuides
        guard snapFeel.reach(guides == CanvasSnapGuides() ? nil : guides), traitCollection.userInterfaceIdiom != .phone else { return }
        haptics.play(.alignment, at: location)
    }

    /// A touch on the board written on gives it first responder, unless a card's text is being
    /// typed, which keeps its own. The phone's board is left as it was.
    private func claimHistoryResponder() {
        guard traitCollection.userInterfaceIdiom == .pad, session.isWriting, session.textEdit == nil else { return }
        historyResponder.becomeFirstResponderOnNextTurn()
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        session.doubleTap(atViewPoint: recognizer.location(in: view))
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, session.isWriting else { return }
        session.longPress(atViewPoint: recognizer.location(in: view))
        haptics.play(.commit, at: recognizer.location(in: view))
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer !== twoFingerPan, gestureRecognizer !== pinch else { return true }
        let viewPoint = touch.location(in: view)
        // The card being edited keeps its touches: they place the cursor and select text.
        if let editedIdentifier = session.textEdit?.nodeIdentifier, isPoint(viewPoint, insideCardWithIdentifier: editedIdentifier) { return false }
        // In Read, a drag inside the tapped card scrolls its content instead of the board.
        if gestureRecognizer === drag, !session.isWriting, let focusedIdentifier = session.focusedNodeIdentifier,
           isPoint(viewPoint, insideCardWithIdentifier: focusedIdentifier) { return false }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        let boardRecognizers: [UIGestureRecognizer] = [twoFingerPan, pinch]
        if boardRecognizers.contains(gestureRecognizer) && boardRecognizers.contains(otherGestureRecognizer) { return true }
        // A double tap is a tap followed by another; both are told. A tap on a link or a
        // button inside a card is that control's too, so the board's taps never make
        // the card's own recognizers fail.
        let tapRecognizers: [UIGestureRecognizer] = [tap, doubleTap]
        guard tapRecognizers.contains(gestureRecognizer) else { return false }
        return tapRecognizers.contains(otherGestureRecognizer) || otherGestureRecognizer.view !== view
    }

    private func isPoint(_ viewPoint: CGPoint, insideCardWithIdentifier identifier: String) -> Bool {
        guard let node = session.file.node(withIdentifier: identifier) else { return false }
        return session.viewport.viewFrame(forBoardFrame: session.frame(of: node)).contains(viewPoint)
    }

    // MARK: Keyboard

    /// Moves the board so the card being edited is above the keyboard.
    private func revealEditedCard(aboveKeyboardWithScreenFrame keyboardScreenFrame: CGRect?) {
        guard let editedIdentifier = session.textEdit?.nodeIdentifier, let keyboardScreenFrame, let window = view.window else { return }
        let keyboardFrame = view.convert(keyboardScreenFrame, from: window.screen.coordinateSpace)
        let coveredHeight = max(view.bounds.maxY - max(keyboardFrame.minY, view.bounds.minY), 0)
        guard coveredHeight > 0, coveredHeight < view.bounds.height else { return }
        session.reveal(nodeWithIdentifier: editedIdentifier, in: CGRect(x: 0, y: 0, width: view.bounds.width, height: view.bounds.height - coveredHeight))
    }
}
#endif
