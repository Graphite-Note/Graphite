/**
 * File: InteractionHintsHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Hosted tests of the iPad's hints in the running app: the PDF's hint shows once with the first PDF read
 *              by a person whose Apple Pencil has been seen and not with the second, a touch anywhere takes it
 *              away, none shows while the Pencil is down, and the card sits clear of the page's top lines.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class InteractionHintsHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []
    private var windows: [UIWindow] = []
    private var coordinator: InteractionHintCoordinator!
    /// Times the hints' waits, which the test moves.
    private let clock = HostedControlledClock()

    override func setUp() async throws {
        let state = try IsolatedDeviceState.make(prefix: "InteractionHintsHosted", for: self)
        coordinator = InteractionHintCoordinator(defaults: state.preferences, isIPad: true, clock: clock)
        InteractionHints.shared.use(coordinator: coordinator, clock: clock, isEnabled: true)
    }

    override func tearDown() async throws {
        InteractionHints.shared.use(coordinator: InteractionHintCoordinator(defaults: UserDefaults(suiteName: "InteractionHintsHostedSpare") ?? .standard, isIPad: false),
                                    isEnabled: false)
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) }
        temporaryLocations = []
    }

    private func makeWindow() throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        windows.append(window)
        return window
    }

    /// Shows a PDF being read, in a window of its own.
    private func showReadingPDF(named name: String) async throws -> (window: UIWindow, coordinator: PDFAnnotationCoordinator) {
        let location = try makeHostedBlankNotebook(named: name, pageCount: 2)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = false
        let window = try makeWindow()
        window.rootViewController = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        window.makeKeyAndVisible()
        try await waitUntil("the pane made the PDF's view") { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator != nil }
        return (window, try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator))
    }

    private func attachScreenshot(of window: UIWindow, named name: String) async throws {
        if let card = InteractionHints.shared.card {
            XCTAssertEqual(card.alpha, 1, "model alpha")
            XCTAssertFalse(card.isHidden)
            XCTAssertTrue(card.superview === window, "in the window: \(String(describing: card.superview))")
            XCTAssertEqual(window.subviews.last, card)
            try await waitUntil("the card has come in") { (card.layer.presentation()?.opacity ?? 1) > 0.99 && card.layer.presentation()?.affineTransform().a ?? 1 > 0.99 }
        }
        // The layer tree, which draws the card laid over the window (drawHierarchy leaves a window's own later subviews out).
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
            window.layer.render(in: context.cgContext)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        if let card = InteractionHints.shared.card {
            let cardPicture = UIGraphicsImageRenderer(bounds: card.bounds).image { _ in card.drawHierarchy(in: card.bounds, afterScreenUpdates: true) }
            let cardAttachment = XCTAttachment(image: cardPicture)
            cardAttachment.name = name + " (the card alone)"
            cardAttachment.lifetime = .keepAlways
            add(cardAttachment)
        }
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The first PDF a person with a Pencil reads says the Pencil writes on it; the second says nothing, and a touch takes the card away.
    func testThePDFHintShowsOnceWithTheFirstPDFAndNotTheSecond() async throws {
        coordinator.pencilWasSeen()
        let (window, first) = try await showReadingPDF(named: "HintFirst")
        try await waitUntil("the PDF waits for its page to settle") { self.clock.requestedDurations.contains(.seconds(InteractionHintPDFWatcher.settlingSeconds)) }
        clock.endSleeps()
        await first.pencilHintArrivalCheck?.value
        try await waitUntil("the hint shows with the first PDF") { InteractionHints.shared.presentedHint == .pencilWritesOnPages }
        let card = try XCTUnwrap(InteractionHints.shared.card)
        XCTAssertEqual(card.titleLabel.text, "Just write")
        XCTAssertEqual(card.messageLabel.text, "Your Apple Pencil writes on the page straight away, even in Reading.")
        XCTAssertEqual(card.gotItButton.configuration?.title, "Got it")
        XCTAssertGreaterThanOrEqual(card.gotItButton.bounds.height, 44, "A fingertip-sized button.")
        XCTAssertGreaterThanOrEqual(card.frame.minY, InteractionHintPlacement.reservedTopHeight, "Clear of the page's top lines.")
        XCTAssertTrue(window.bounds.contains(card.frame))
        XCTAssertEqual(coordinator.shownHints, [.pencilWritesOnPages])
        try await attachScreenshot(of: window, named: "The hint on the first PDF")

        InteractionHints.shared.dismiss()
        try await waitUntil("the card is gone") { card.superview == nil }

        window.isHidden = true
        window.rootViewController = nil
        let (_, second) = try await showReadingPDF(named: "HintSecond")
        try await waitUntil("the second PDF waits for its page to settle") { self.clock.requestedDurations.contains(.seconds(InteractionHintPDFWatcher.settlingSeconds)) }
        clock.endSleeps()
        await second.pencilHintArrivalCheck?.value
        XCTAssertNil(InteractionHints.shared.card, "The hint shows once ever: the second PDF has none.")
    }

    /// A PDF being written on, or one read by a person whose Pencil has not been seen, shows no hint.
    func testNoHintForAPDFAlreadyWrittenOnOrWithoutAPencil() async throws {
        let (_, pdf) = try await showReadingPDF(named: "HintNoPencil")
        try await waitUntil("the PDF waits for its page to settle") { self.clock.requestedDurations.contains(.seconds(InteractionHintPDFWatcher.settlingSeconds)) }
        clock.endSleeps()
        await pdf.pencilHintArrivalCheck?.value
        XCTAssertNil(InteractionHints.shared.card, "No Pencil seen yet.")
        XCTAssertTrue(coordinator.shownHints.isEmpty)
    }

    func testATouchAnywhereTakesTheHintAwayAndTheTouchStillArrives() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let window = try makeWindow()
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        let page = UIView(frame: window.bounds)
        controller.view.addSubview(page)
        var touchesThatArrived = 0
        let tap = UITapGestureRecognizer(target: nil, action: nil)
        let counter = TouchCounter { touchesThatArrived += 1 }
        page.addGestureRecognizer(counter)
        page.addGestureRecognizer(tap)

        XCTAssertTrue(InteractionHints.shared.show(.keyboardShortcuts, anchor: nil, in: window))
        let card = try XCTUnwrap(InteractionHints.shared.card)
        XCTAssertEqual(card.titleLabel.text, "Keyboard shortcuts")
        XCTAssertEqual(card.messageLabel.text, "Hold ⌘ to see Graphite’s shortcuts.")
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [CGPoint(x: 100, y: 300)])
        touches.end()
        try await waitUntil("the card is taken away by a touch elsewhere") { InteractionHints.shared.card == nil }
        XCTAssertEqual(touchesThatArrived, 1, "The touch that ended the hint still reached the page.")
        XCTAssertFalse(coordinator.canShow(.pencilDrawsHere), "One hint a session.")
    }

    func testNoHintShowsWhileThePencilIsDown() async throws {
        let window = try makeWindow()
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        coordinator.pencilDidTouch()
        XCTAssertFalse(InteractionHints.shared.show(.pencilDrawsHere, anchor: CGRect(x: 300, y: 400, width: 44, height: 44), in: window))
        XCTAssertNil(InteractionHints.shared.card)
        coordinator.pencilDidLift()
        coordinator.typingDidHappen()
        XCTAssertFalse(InteractionHints.shared.show(.pencilDrawsHere, anchor: CGRect(x: 300, y: 400, width: 44, height: 44), in: window), "Nor while typing.")
    }

    func testThePencilHintGoesBesideTheHoverPointNeverOverItOrTheTopLines() async throws {
        let window = try makeWindow()
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        let point = CGRect(x: 380, y: 160, width: 44, height: 44)
        XCTAssertTrue(InteractionHints.shared.show(.pencilDrawsHere, pencilActions: InteractionHintPencilActions(doubleTapStartsDrawing: true, squeezeStartsDrawing: true),
                                                   anchor: point, in: window))
        let card = try XCTUnwrap(InteractionHints.shared.card)
        XCTAssertFalse(card.frame.intersects(point))
        XCTAssertGreaterThanOrEqual(card.frame.minY, InteractionHintPlacement.reservedTopHeight)
        XCTAssertEqual(card.messageLabel.text, "Double-tap or squeeze your Apple Pencil to start a drawing at this line.")
        try await attachScreenshot(of: window, named: "The hint beside the Pencil's hover point")
    }
}

/// Counts the touches that begin on its view, letting each go on.
private final class TouchCounter: UIGestureRecognizer {
    private let didBegin: () -> Void

    init(didBegin: @escaping () -> Void) {
        self.didBegin = didBegin
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        didBegin()
        state = .failed
    }
}
#endif
