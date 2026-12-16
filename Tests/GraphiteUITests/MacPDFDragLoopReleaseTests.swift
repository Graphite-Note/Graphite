/**
 * File: MacPDFDragLoopReleaseTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: PDFKit's drag loop on the Mac ends once the mouse button is up, also when the mouse-up never reaches it,
 *              keeps following a drag while the button is held, and leaves no second mouse-up behind (HUNT-436).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 16/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPDFDragLoopReleaseTests: XCTestCase {
    private static let pageSize = CGSize(width: 400, height: 600)
    /// Long enough for a drag held past the bottom edge to keep autoscrolling for the whole test.
    private static let pageCount = 40
    /// A drag PDFKit is still in after this long has missed its ending: the safety mouse-up then ends it, and the test fails.
    private static let safetyReleaseSeconds: TimeInterval = 6

    private struct Fixture {
        let view: GraphiteMacPDFView
        let window: NSWindow
    }

    private func makeFixture(pressedMouseButtons: @escaping () -> Int) throws -> Fixture {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        // PDFKit's loop leaves the mouse-up it ends on in the queue, where no event loop of a package test takes it.
        addTeardownBlock { @MainActor in NSApp.discardEvents(matching: .any, before: nil) }
        let pdfData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let consumer = try XCTUnwrap(CGDataConsumer(data: pdfData as CFMutableData))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        let pageText = (1...30).map { lineNumber in "Line \(lineNumber): the gain sets the bandwidth of the stage." }.joined(separator: "\n")
        for _ in 0..<Self.pageCount {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSAttributedString(string: pageText, attributes: [.font: NSFont.systemFont(ofSize: 11)])
                .draw(in: mediaBox.insetBy(dx: 30, dy: 30))
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()

        let view = GraphiteMacPDFView(frame: CGRect(origin: .zero, size: Self.pageSize))
        view.document = try XCTUnwrap(PDFDocument(data: pdfData as Data))
        view.autoScales = true
        view.dragLoopRelease = MacPDFDragLoopRelease(pressedMouseButtons: pressedMouseButtons)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.showInvisibly()
        view.layoutDocumentView()
        addTeardownBlock { window.close() }
        return Fixture(view: view, window: window)
    }

    private func mouseEvent(_ type: NSEvent.EventType, atWindowPoint windowPoint: CGPoint, in fixture: Fixture) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: windowPoint, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: fixture.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// A point on the first page's text, in window coordinates.
    private func textPoint(in fixture: Fixture) throws -> CGPoint {
        let page = try XCTUnwrap(fixture.view.document?.page(at: 0))
        let characterBounds = page.characterBounds(at: 40)
        XCTAssertFalse(characterBounds.isEmpty, "The page has text to drag over.")
        let viewPoint = fixture.view.convert(CGPoint(x: characterBounds.midX, y: characterBounds.midY), from: page)
        return fixture.view.convert(viewPoint, to: nil)
    }

    /// Mouse-ups the test's timers post while PDFKit's loop runs.
    private var safetyRelease: NSEvent?
    private var realMouseUp: NSEvent?
    private var neededSafetyRelease = false

    @objc private func postSafetyRelease() {
        neededSafetyRelease = true
        safetyRelease.map { release in NSApp.postEvent(release, atStart: true) }
    }

    @objc private func postRealMouseUp() {
        realMouseUp.map { release in NSApp.postEvent(release, atStart: false) }
    }

    /// Presses on the text and drags below the window's bottom edge, which makes PDFKit autoscroll and select on,
    /// then returns how long PDFKit's loop ran and whether the safety mouse-up had to end it.
    private func dragPastTheBottomEdge(in fixture: Fixture, realMouseUpAfterSeconds: TimeInterval? = nil) throws
        -> (elapsedSeconds: TimeInterval, neededSafetyRelease: Bool) {
        let pressPoint = try textPoint(in: fixture)
        let pointBelowTheWindow = CGPoint(x: pressPoint.x, y: -40)
        NSApp.postEvent(try mouseEvent(.leftMouseDragged, atWindowPoint: pointBelowTheWindow, in: fixture), atStart: false)
        neededSafetyRelease = false
        safetyRelease = try mouseEvent(.leftMouseUp, atWindowPoint: pointBelowTheWindow, in: fixture)
        let safetyTimer = Timer(timeInterval: Self.safetyReleaseSeconds, target: self, selector: #selector(postSafetyRelease), userInfo: nil, repeats: false)
        RunLoop.main.add(safetyTimer, forMode: .common)
        var realMouseUpTimer: Timer?
        if let realMouseUpAfterSeconds {
            realMouseUp = try mouseEvent(.leftMouseUp, atWindowPoint: pointBelowTheWindow, in: fixture)
            let timer = Timer(timeInterval: realMouseUpAfterSeconds, target: self, selector: #selector(postRealMouseUp), userInfo: nil, repeats: false)
            RunLoop.main.add(timer, forMode: .common)
            realMouseUpTimer = timer
        }
        let began = Date()
        fixture.view.mouseDown(with: try mouseEvent(.leftMouseDown, atWindowPoint: pressPoint, in: fixture))
        let elapsedSeconds = Date().timeIntervalSince(began)
        safetyTimer.invalidate()
        realMouseUpTimer?.invalidate()
        return (elapsedSeconds, neededSafetyRelease)
    }

    private func queuedMouseUp() -> NSEvent? {
        NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .eventTracking, dequeue: true)
    }

    /// The state found in a hung app: the button up, PDFKit's loop never given the mouse-up, autoscrolling on.
    func testADragWhoseMouseUpIsLostEndsOnceTheButtonIsUp() throws {
        let buttonReleasedAt = Date().addingTimeInterval(0.3)
        let fixture = try makeFixture { Date() < buttonReleasedAt ? 1 : 0 }

        let drag = try dragPastTheBottomEdge(in: fixture)

        XCTAssertFalse(drag.neededSafetyRelease, "PDFKit's loop ran until the test's own mouse-up, \(Self.safetyReleaseSeconds) s later.")
        XCTAssertLessThan(drag.elapsedSeconds, 2, "The loop ends a moment after the button is let go.")
        XCTAssertTrue(fixture.view.dragLoopRelease.hasSentRelease)
        XCTAssertNotNil(fixture.view.currentSelection, "The text dragged over stays selected.")
        XCTAssertNil(queuedMouseUp(), "No mouse-up is left for the view to read as a second letting go.")
    }

    func testADragKeepsGoingWhileTheButtonIsHeld() throws {
        let fixture = try makeFixture { 1 }

        let drag = try dragPastTheBottomEdge(in: fixture, realMouseUpAfterSeconds: 0.8)

        XCTAssertFalse(drag.neededSafetyRelease)
        XCTAssertGreaterThanOrEqual(drag.elapsedSeconds, 0.7, "A held button is not let go of for the user.")
        XCTAssertFalse(fixture.view.dragLoopRelease.hasSentRelease, "The real mouse-up ended the drag.")
    }

    func testTheMouseUpSentHereIsTakenAwayAndIgnoredButNeverTheUsers() throws {
        let fixture = try makeFixture { 0 }
        let pressTimestamp: TimeInterval = 1_000
        fixture.view.dragLoopRelease.sendRelease(in: fixture.window, pressTimestamp: pressTimestamp)
        fixture.view.dragLoopRelease.takeAwayUnreadRelease()
        XCTAssertNil(queuedMouseUp(), "The mouse-up sent at the head of the queue is taken away.")

        // The user's mouse-up comes after the press; the one sent carries the press's own time.
        let usersMouseUp = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: CGPoint(x: 10, y: 10), modifierFlags: [],
                                                            timestamp: pressTimestamp + 0.05, windowNumber: fixture.window.windowNumber,
                                                            context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        NSApp.postEvent(usersMouseUp, atStart: false)
        fixture.view.dragLoopRelease.sendRelease(in: fixture.window, pressTimestamp: pressTimestamp)
        fixture.view.dragLoopRelease.takeAwayUnreadRelease()
        let firstQueued = try XCTUnwrap(queuedMouseUp(), "A mouse-up of the user's is never taken away.")
        XCTAssertFalse(fixture.view.dragLoopRelease.isRelease(firstQueued))
        let secondQueued = try XCTUnwrap(queuedMouseUp(), "The one sent behind the user's is left, and the view ignores it.")
        XCTAssertTrue(fixture.view.dragLoopRelease.isRelease(secondQueued))
    }
}
#endif
