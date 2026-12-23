/**
 * File: ThreeFingerEditingGesturesHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: UIKit's own check of iPadOS's three-finger editing gestures, asked for the views of a PDF, a note and
 *              a drawing: refused while Apple Pencil writes and when turned off in Settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

/// HUNT-422: a hand resting while Apple Pencil writes double-tapped with three fingers and undid the writing.
///
/// The simulator never makes UIKit's three-finger recognizers (they need a real screen's touches), and a test cannot
/// make the gesture. So the test asks UIKit's own check, the one its double tap, swipe and pinch run as they begin
/// (`UIUndoGestureInteraction.privateEditingInteractionOptions`, by its Objective-C name, in the test bundle only):
/// it walks from the first responder through every responder after it, and lets the gestures begin only when each one
/// allows them. A Pencil stroke is a stand-in touch given to palm rejection's own Pencil follower.
@MainActor
final class ThreeFingerEditingGesturesHostedTests: XCTestCase {
    private var window: UIWindow?
    private var restorePreferences: [() -> Void] = []
    private let event = UIEvent()

    override func setUp() async throws {
        PencilActivity.forgetPencil()
        try await waitUntilThePencilIsAway()
        restorePreferences = [
            HostedDevicePreferences.set(true, forKey: ThreeFingerEditingGestures.preferenceKey),
            HostedDevicePreferences.set(true, forKey: PalmRejectionPreference.key),
        ]
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        PencilActivity.forgetPencil()
        for restore in restorePreferences { restore() }
        restorePreferences = []
    }

    // MARK: UIKit's check

    /// UIKit's three-finger editing interaction, which lives in the scene's text effects window.
    private func undoGestureInteraction() throws -> NSObject {
        let selector = NSSelectorFromString("allWindowsIncludingInternalWindows:onlyVisibleWindows:")
        let windowClass: AnyClass = try XCTUnwrap(object_getClass(UIWindow.self))
        guard class_respondsToSelector(windowClass, selector) else { throw UIKitNameChanged("UIKit no longer lists its internal windows by this name.") }
        typealias AllWindows = @convention(c) (AnyClass, Selector, Bool, Bool) -> NSArray
        let allWindows = unsafeBitCast(class_getMethodImplementation(windowClass, selector), to: AllWindows.self)(UIWindow.self, selector, true, false)
        func interaction(in view: UIView) -> NSObject? {
            if let found = view.interactions.first(where: { candidate in String(describing: type(of: candidate)) == "UIUndoGestureInteraction" }) {
                return found as? NSObject
            }
            return view.subviews.lazy.map(interaction(in:)).first { found in found != nil } ?? nil
        }
        for case let listedWindow as UIWindow in allWindows {
            if let found = interaction(in: listedWindow) { return found }
        }
        throw UIKitNameChanged("UIKit's three-finger editing interaction was not found under its Objective-C name.")
    }

    /// Whether UIKit lets a three-finger editing gesture begin now, by its own check.
    private func uiKitLetsTheGesturesBegin() throws -> Bool {
        let interaction = try undoGestureInteraction()
        let selector = NSSelectorFromString("privateEditingInteractionOptions")
        guard interaction.responds(to: selector) else { throw UIKitNameChanged("UIKit's check is no longer under this name.") }
        typealias Options = @convention(c) (NSObject, Selector) -> Int
        return unsafeBitCast(interaction.method(for: selector), to: Options.self)(interaction, selector) != 0
    }

    // MARK: Views

    private func show(_ content: UIView) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let shownWindow = UIWindow(windowScene: scene)
        shownWindow.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let controller = UIViewController()
        controller.view.addSubview(content)
        shownWindow.rootViewController = controller
        shownWindow.makeKeyAndVisible()
        window = shownWindow
    }

    /// Gives `view` the keyboard focus, as a tap in a note or the Pencil on a page does.
    private func focus(_ view: UIView) {
        if let note = view as? MarkdownTextView { note.beginEditing() } else { view.becomeFirstResponder() }
    }

    /// A Pencil stroke's start on `page`, as palm rejection's Pencil follower hears it.
    private func pencilTouchesDown(on page: UIView) -> (follower: PencilActivityRecognizer, touch: StandInTouch) {
        let follower = PencilActivityRecognizer(target: nil, action: nil)
        page.addGestureRecognizer(follower)
        let pencil = StandInTouch(type: .pencil, phase: .began, timestamp: PencilActivity.now)
        follower.touchesBegan([pencil], with: event)
        return (follower, pencil)
    }

    private func lift(_ pencil: StandInTouch, heardBy follower: PencilActivityRecognizer) {
        pencil.standInTimestamp = PencilActivity.now
        pencil.standInPhase = .ended
        follower.touchesEnded([pencil], with: event)
    }

    /// A Pencil put away counts as just lifted (`PencilActivity.forgetPencil`): a hand is the writing one for palm
    /// rejection's moment after.
    private func waitUntilThePencilIsAway() async throws {
        try await waitUntil("the Pencil is away") { !PencilActivity.isActive(at: PencilActivity.now) }
    }

    // MARK: Tests

    func testOnAPDFAHandWhileThePencilWritesNeverUndoesAndThreeFingersUndoOnceItIsAway() async throws {
        let pdfView = GraphitePDFDisplayView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        let pencilHost = PencilToolPickerHostView()
        pdfView.addSubview(pencilHost)
        try show(pdfView)
        XCTAssertTrue(pencilHost.becomeFirstResponder(), "The Pencil's host holds the keyboard focus while annotating.")
        XCTAssertTrue(try uiKitLetsTheGesturesBegin(), "With the Pencil away, three fingers undo.")

        let (follower, pencil) = pencilTouchesDown(on: pdfView)
        XCTAssertFalse(try uiKitLetsTheGesturesBegin(), "A hand resting while the Pencil writes never undoes.")
        XCTAssertEqual(pencilHost.editingInteractionConfiguration, .default,
                       "The focused view's own answer, which the system keeps, follows only the setting.")
        lift(pencil, heardBy: follower)
        XCTAssertFalse(try uiKitLetsTheGesturesBegin(), "Just after the lift, a hand landing again is the writing one.")
        // Once the Pencil is away, past palm rejection's moment, three fingers undo.
        PencilActivity.forgetPencil()
        try await waitUntilThePencilIsAway()
        XCTAssertTrue(try uiKitLetsTheGesturesBegin())
        withExtendedLifetime(pencil) {}
    }

    func testWithPalmRejectionOffAHandWhileThePencilWritesStillUndoes() throws {
        restorePreferences.append(HostedDevicePreferences.set(false, forKey: PalmRejectionPreference.key))
        let pdfView = GraphitePDFDisplayView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        let pencilHost = PencilToolPickerHostView()
        pdfView.addSubview(pencilHost)
        try show(pdfView)
        XCTAssertTrue(pencilHost.becomeFirstResponder())
        let (_, pencil) = pencilTouchesDown(on: pdfView)
        XCTAssertTrue(try uiKitLetsTheGesturesBegin())
        withExtendedLifetime(pencil) {}
    }

    func testTurnedOffInSettingsThreeFingersNeverUndoInAPDFANoteOrADrawing() throws {
        restorePreferences.append(HostedDevicePreferences.set(false, forKey: ThreeFingerEditingGestures.preferenceKey))
        let pdfView = GraphitePDFDisplayView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        let pencilHost = PencilToolPickerHostView()
        pdfView.addSubview(pencilHost)
        let note = MarkdownTextView()
        note.frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        note.text = "A note"
        let drawing = HistoryCanvasView(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        let drawingHost = PencilToolPickerHostView()
        drawing.addSubview(drawingHost)
        let content = UIView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        for page in [pdfView, note, drawing] as [UIView] { content.addSubview(page) }
        try show(content)

        for (name, focusedView) in [("PDF", pencilHost), ("note", note), ("drawing", drawingHost)] as [(String, UIView)] {
            focus(focusedView)
            XCTAssertTrue(focusedView.isFirstResponder, "The \(name) takes the focus.")
            XCTAssertFalse(try uiKitLetsTheGesturesBegin(), "Turned off, three fingers do nothing in a \(name).")
            XCTAssertEqual(focusedView.editingInteractionConfiguration, .none, "The system is told so for a \(name) too.")
        }
        restorePreferences.append(HostedDevicePreferences.set(true, forKey: ThreeFingerEditingGestures.preferenceKey))
        XCTAssertTrue(try uiKitLetsTheGesturesBegin(), "Turned on again, it applies to the next gesture.")
    }

    func testInANoteADrawingWrittenOnRefusesAHandAndTypingKeepsTheGestures() throws {
        let note = MarkdownTextView()
        note.frame = CGRect(x: 0, y: 0, width: 600, height: 800)
        note.text = "A note with a drawing"
        let drawing = HistoryCanvasView(frame: CGRect(x: 0, y: 100, width: 600, height: 300))
        let drawingHost = PencilToolPickerHostView()
        drawing.addSubview(drawingHost)
        note.addSubview(drawing)
        try show(note)

        focus(note)
        XCTAssertTrue(note.isFirstResponder)
        XCTAssertTrue(try uiKitLetsTheGesturesBegin(), "Typing in a note, three fingers undo.")
        XCTAssertTrue(drawingHost.becomeFirstResponder())
        let (_, pencil) = pencilTouchesDown(on: drawing)
        XCTAssertFalse(try uiKitLetsTheGesturesBegin(), "A hand resting on a drawing in a note while the Pencil writes never undoes.")
        withExtendedLifetime(pencil) {}
    }
}

/// UIKit's internal names, which the test reaches its check by, changed: the test must be brought up to date.
private struct UIKitNameChanged: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
#endif
