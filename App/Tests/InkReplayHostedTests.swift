/**
 * File: InkReplayHostedTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: On the iPad and the iPhone, a replayed recording over a PDF: the canvas steps aside for the replay's writing
 *              and comes back with its ink, a stroke tapped chooses its time, and the player fits the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
#if os(iOS)
import PDFKit
import SwiftUI
import XCTest
@testable import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

/// The recording makes no sound: its player is `SilentReplayAudio`.
@MainActor
final class InkReplayHostedTests: XCTestCase {
    private var window: UIWindow?
    private var audio: SilentReplayAudio?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        audio = nil
    }

    private struct ReplayedPDF: View {
        let session: PDFSession
        let replay: InkReplayModel

        var body: some View {
            GraphitePDFView(session: session, input: PDFAnnotationInput(isEnabled: session.isWriting, drawsWithFinger: false, showsToolPicker: false))
                .modifier(InkReplayPresentation(replay: replay, session: session, isMarkingUp: session.isWriting, isRecording: false, choose: { _ in }))
        }
    }

    private func show<Content: View>(_ content: Content, size: CGSize? = nil) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = size.map { size in CGRect(origin: .zero, size: size) } ?? scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        self.window = window
    }

    private func openedReplay() async throws -> (session: PDFSession, view: GraphitePDFDisplayView, replay: InkReplayModel) {
        let vault = try TemporaryVault.make(prefix: "InkReplayHosted", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault).location)
        // As the menu's choice of a recording leaves writing, which an iPad opens a PDF in.
        session.isWriting = false
        let replay = InkReplayModel(makeAudio: { [weak self] _ in
            let audio = SilentReplayAudio(length: InkReplayTestNotebook.recordingSeconds)
            self?.audio = audio
            return audio
        })
        try show(ReplayedPDF(session: session, replay: replay))
        try await waitUntil("the PDF's view is there") { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator != nil }
        let view = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        try await waitUntil("the page's canvas shows its ink") { self.canvas(ofPageAt: 0, in: view)?.drawing.strokes.count == 3 }
        try await waitUntil("the recording is found") { !replay.recordings.isEmpty }
        replay.open(try XCTUnwrap(replay.recordings.first), in: session, view: view, vaultRoot: vault.root)
        try await waitUntil("the replay is ready") { replay.phase == .ready }
        try await waitUntil("the replay's writing shows") { self.pageViews(in: view).contains { pageView in pageView.isSettled } }
        return (session, view, replay)
    }

    private func canvas(ofPageAt pageIndex: Int, in view: GraphitePDFDisplayView) -> PDFPageCanvasView? {
        guard let page = view.document?.page(at: pageIndex) else { return nil }
        return view.annotationCoordinator?.canvasesByPage[ObjectIdentifier(page)]
    }

    private func pageViews(in view: UIView) -> [InkReplayPageView] {
        view.subviews.flatMap { subview in ((subview as? InkReplayPageView).map { pageView in [pageView] } ?? []) + pageViews(in: subview) }
    }

    private func attachScreen(named name: String) {
        guard let window else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTheCanvasStepsAsideForTheReplayAndComesBackWithItsInk() async throws {
        let (session, view, replay) = try await openedReplay()
        let changeVersion = session.changeVersion
        let canvas = try XCTUnwrap(canvas(ofPageAt: 0, in: view)), overlay = try XCTUnwrap(canvas.overlayView)
        XCTAssertTrue(overlay.isInkHidden)
        XCTAssertEqual(canvas.alpha, 0)
        let page = try XCTUnwrap(view.document?.page(at: 0)), pageView = try XCTUnwrap(pageViews(in: view).first)
        let pageFrame = view.convert(page.bounds(for: .cropBox), from: page), shownFrame = pageView.convert(pageView.bounds, to: view)
        XCTAssertEqual(shownFrame.minX, pageFrame.minX, accuracy: 1)
        XCTAssertEqual(shownFrame.minY, pageFrame.minY, accuracy: 1)
        XCTAssertEqual(shownFrame.width, pageFrame.width, accuracy: 1)

        replay.seek(to: 6)
        XCTAssertEqual(audio?.currentSeconds, 6)
        try await waitUntil("the first stroke is there") { pageView.isSettled && pageView.shownCount == 1 }
        attachScreen(named: "Replay at 6 seconds")
        view.scaleFactor *= 1.5
        try await waitUntil("the page is placed after a zoom") {
            let zoomedFrame = view.convert(page.bounds(for: .cropBox), from: page), placedFrame = pageView.convert(pageView.bounds, to: view)
            return abs(zoomedFrame.width - placedFrame.width) < 1 && abs(zoomedFrame.minY - placedFrame.minY) < 1
        }

        replay.close()
        XCTAssertFalse(overlay.isInkHidden)
        XCTAssertEqual(canvas.alpha, 1)
        XCTAssertEqual(canvas.drawing.strokes.count, 3)
        XCTAssertTrue(pageViews(in: view).isEmpty)
        XCTAssertEqual(session.changeVersion, changeVersion, "Nothing of the PDF changed.")
        XCTAssertFalse(session.undoAvailability.canUndo)
    }

    func testAStrokeIsTouchedAndThePageBesideItIsNot() async throws {
        let (_, view, replay) = try await openedReplay()
        let pageView = try XCTUnwrap(pageViews(in: view).first)
        let scale = pageView.bounds.width / pageView.ink.pageSize.width
        func touched(_ point: CGPoint) -> UIView? { view.hitTest(pageView.convert(CGPoint(x: point.x * scale, y: point.y * scale), to: view), with: nil) }
        XCTAssertTrue(touched(CGPoint(x: 120, y: 300)) === pageView)
        XCTAssertFalse(touched(CGPoint(x: 120, y: 250)) === pageView, "Scrolling and the page's text take it.")
        XCTAssertFalse(touched(CGPoint(x: 120, y: 200)) === pageView, "Writing from before the recording has no time.")
        replay.close()
    }

    func testWritingClosesTheReplay() async throws {
        let (session, view, replay) = try await openedReplay()
        session.isWriting = true
        try await waitUntil("the replay has closed") { !replay.isOpen }
        let canvas = try XCTUnwrap(canvas(ofPageAt: 0, in: view))
        try await waitUntil("the canvas takes the Pencil") { canvas.isUserInteractionEnabled && canvas.alpha == 1 }
        session.isWriting = false
    }

    func testThePlayerFitsAPhoneAtEveryTextSize() async throws {
        let (_, _, replay) = try await openedReplay()
        for (name, textSize) in [("standard", DynamicTypeSize.large), ("largest", .accessibility5)] {
            let bar = InkReplayPlayerBar(replay: replay, choose: { _ in }).environment(\.dynamicTypeSize, textSize)
            let fitting = UIHostingController(rootView: bar).sizeThatFits(in: CGSize(width: 375, height: 600))
            XCTAssertLessThanOrEqual(fitting.width, 375, name)
            XCTAssertGreaterThanOrEqual(fitting.height, InkReplayPlayerBar.touchSide, name)
            XCTAssertLessThanOrEqual(fitting.height, 160, name)
        }
        attachScreen(named: "Replay's player")
        replay.close()
    }
}
#endif
