/**
 * File: DrawingReplayHostedTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: On the iPad and the iPhone, a replayed recording over the drawing editor's canvas: strips cover its ink, follow its
 *              scroll and zoom and go again, a stroke tapped chooses its time, and a save keeps the recording.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */
#if os(iOS)
import PencilKit
import SwiftUI
import XCTest
@testable import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

/// The recording makes no sound: its player is `SilentReplayAudio`.
@MainActor
final class DrawingReplayHostedTests: XCTestCase {
    private var window: UIWindow?
    private var audio: SilentReplayAudio?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        audio = nil
    }

    private let lecture = InkRecording(address: "obsidian://open?vault=Studies&file=Lecture.m4a", start: InkReplayTestNotebook.recordingStart,
                                       lengthSeconds: InkReplayTestNotebook.recordingSeconds)

    /// Writing at 5 and 20 seconds at the top, one stroke from before the recording under it, and writing at 40 seconds far below.
    private var drawing: PKDrawing {
        PKDrawing(strokes: [InkReplayTestNotebook.stroke(y: 100, at: 5), InkReplayTestNotebook.stroke(y: 200, at: nil),
                            InkReplayTestNotebook.stroke(y: 300, at: 20), InkReplayTestNotebook.stroke(y: 2_600, at: 40)])
    }

    private func show<Content: View>(_ content: Content) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: content)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        self.window = window
    }

    private func descendants<Kind: UIView>(of view: UIView, matching kind: Kind.Type) -> [Kind] {
        view.subviews.flatMap { subview in ((subview as? Kind).map { match in [match] } ?? []) + descendants(of: subview, matching: kind) }
    }

    /// The canvas of an editor showing the drawing, as the replay's presentation has it, and a replay of it that is ready.
    private func openedReplay(paper: DrawingPaper = .plain) async throws -> (canvas: InfiniteCanvasView, controller: DrawingCanvasController, replay: InkReplayModel) {
        let vault = try TemporaryVault.make(prefix: "DrawingReplayHosted", for: self)
        try vault.writeFile("Lecture.m4a", text: "no sound")
        let recordedWriting = DrawingRecordedWriting(recordings: [lecture])
        let controller = DrawingCanvasController(paper: paper)
        let canvas = InfiniteCanvasView()
        canvas.canvasWidth = 760
        controller.canvasWidth = 760
        canvas.drawing = drawing
        controller.canvasView = canvas
        let replay = InkReplayModel(makeAudio: { [weak self] _ in
            let audio = SilentReplayAudio(length: InkReplayTestNotebook.recordingSeconds)
            self?.audio = audio
            return audio
        })
        try show(ShownCanvas(canvas: canvas).modifier(DrawingReplayPresentation(replay: replay, controller: controller, recordedWriting: recordedWriting,
                                                                               surroundings: DrawingReplaySurroundings(), choose: { _ in })))
        try await waitUntil("the recording is offered") { replay.recordings == [self.lecture] }
        replay.open(lecture, of: recordedWriting, in: controller, fileLocation: nil, vaultRoot: vault.root)
        try await waitUntil("the replay is ready") { replay.phase == .ready }
        try await waitUntil("the replay's writing shows") { self.strips(on: canvas).contains { strip in strip.pageView.isSettled && !strip.isHidden } }
        return (canvas, controller, replay)
    }

    private struct ShownCanvas: UIViewRepresentable {
        let canvas: InfiniteCanvasView
        func makeUIView(context: Context) -> InfiniteCanvasView { canvas }
        func updateUIView(_ canvas: InfiniteCanvasView, context: Context) {}
    }

    /// From the top.
    private func strips(on canvas: InfiniteCanvasView) -> [DrawingReplayStripView] {
        descendants(of: canvas, matching: DrawingReplayStripView.self).sorted { first, second in first.frame.minY < second.frame.minY }
    }

    private func attachScreen(named name: String) {
        guard let window else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTheReplayCoversTheCanvasAndGivesItBackWithItsInk() async throws {
        let (canvas, controller, replay) = try await openedReplay(paper: DrawingPaper(pattern: .squared, appearsInSavedDrawing: false))
        XCTAssertFalse(canvas.isDrawingEnabled, "Nothing is drawn meanwhile.")
        let strip = try XCTUnwrap(strips(on: canvas).first)
        XCTAssertEqual(strip.frame.minY, 0, accuracy: 0.5)
        XCTAssertEqual(strip.frame.width, 760 * canvas.zoomScale, accuracy: 0.5)

        replay.seek(to: 6)
        XCTAssertEqual(audio?.currentSeconds, 6)
        try await waitUntil("the first stroke is there") { strip.pageView.isSettled && strip.pageView.shownCount == 1 }
        attachScreen(named: "Drawing replayed at 6 seconds")

        canvas.setZoomScale(canvas.minimumZoomScale * 2, animated: false)
        canvas.layoutIfNeeded()
        XCTAssertEqual(strip.frame.width, 760 * canvas.zoomScale, accuracy: 0.5, "It zooms with the canvas.")

        replay.close()
        XCTAssertTrue(strips(on: canvas).isEmpty)
        XCTAssertTrue(canvas.isDrawingEnabled)
        XCTAssertEqual(canvas.drawing.strokes.count, 4)
        XCTAssertEqual(controller.changeCount, 0, "Nothing of the drawing changed.")
        XCTAssertFalse(controller.undoAvailability.canUndo)
    }

    func testTheCanvasGoesToTheWritingAndOnlyStripsNearTheScreenAreKept() async throws {
        let (canvas, _, replay) = try await openedReplay()
        replay.seek(to: 45)
        try await waitUntil("the writing far below is on screen") {
            canvas.visibleDrawingRegion.contains(CGPoint(x: canvas.visibleDrawingRegion.midX, y: 2_600))
        }
        try await waitUntil("its strip shows it") { self.strips(on: canvas).contains { strip in strip.pageView.isSettled && strip.pageView.shownCount == 1 } }
        let keptRegion = canvas.visibleDrawingRegion.insetBy(dx: 0, dy: -2 * 760)
        for strip in strips(on: canvas) { XCTAssertGreaterThan(strip.frame.maxY / canvas.zoomScale, keptRegion.minY) }
        replay.close()
    }

    func testAStrokeIsTouchedAndThePaperBesideItIsNot() async throws {
        let (canvas, _, replay) = try await openedReplay()
        let strip = try XCTUnwrap(strips(on: canvas).first)
        func touched(_ point: CGPoint) -> UIView? {
            canvas.hitTest(CGPoint(x: point.x * canvas.zoomScale, y: point.y * canvas.zoomScale), with: nil)
        }
        XCTAssertTrue(touched(CGPoint(x: 120, y: 300)) === strip.pageView)
        XCTAssertFalse(touched(CGPoint(x: 120, y: 250)) === strip.pageView, "Scrolling takes it.")
        XCTAssertFalse(touched(CGPoint(x: 120, y: 200)) === strip.pageView, "Writing from before the recording has no time.")
        replay.close()
    }

    func testAChangeOfTheDrawingClosesTheReplay() async throws {
        let (canvas, controller, replay) = try await openedReplay()
        controller.paper = DrawingPaper(pattern: .ruled, appearsInSavedDrawing: false)
        try await waitUntil("the replay has closed") { !replay.isOpen }
        XCTAssertTrue(strips(on: canvas).isEmpty)
        XCTAssertTrue(canvas.isDrawingEnabled)
    }

    // MARK: Saving

    private func content(of drawing: PKDrawing, recordings: [InkRecording]) -> DrawingContent {
        DrawingContent(strokeData: drawing.dataRepresentation(), canvasWidth: 760, background: .white, inkRecordings: recordings)
    }

    func testASaveNamesTheRecordingsItsStrokesWereWrittenDuringAndNoOther() async throws {
        let vault = try TemporaryVault.make(prefix: "DrawingReplayHosted", for: self)
        let unrelated = InkRecording(address: "obsidian://open?vault=Studies&file=Other.m4a", start: lecture.start + 1_000, lengthSeconds: 60)
        for format in DrawingFormat.allCases {
            let location = vault.location(of: "Sketch.\(format.fileExtension)")
            _ = try await DrawingFileService().save(content(of: drawing, recordings: [lecture, unrelated]), format: format, to: location, expecting: .absent)
            XCTAssertEqual(DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location), [lecture], "\(format)")
        }
    }

    /// PencilKit writes the same strokes in other bytes each time, so the files are compared by length.
    func testASaveWithoutWritingFromARecordingAddsNothingToTheFile() async throws {
        let earlierWriting = PKDrawing(strokes: [InkReplayTestNotebook.stroke(y: 100, at: nil)])
        let vault = try TemporaryVault.make(prefix: "DrawingReplayHosted", for: self)
        for format in [DrawingFormat.png, .svg] {
            let plain = try await DrawingFileService().fileData(for: content(of: earlierWriting, recordings: []), format: format)
            let offered = try await DrawingFileService().fileData(for: content(of: earlierWriting, recordings: [lecture]), format: format)
            XCTAssertEqual(plain.count, offered.count, "\(format)")
            let location = try vault.writeFile("Sketch.\(format.fileExtension)", data: offered)
            XCTAssertEqual(DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location), [], "\(format)")
        }
    }

    /// A drawing changed and saved while its file was given a recording: Graphite's own version is replaced, and keeps the recording.
    func testTheEditorSavesOverTheVersionThatNamesTheRecording() async throws {
        let vault = try TemporaryVault.make(prefix: "DrawingReplayHosted", for: self).root.resolvingSymlinksInPath()
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        let path = try VaultPath("Sketch.svg"), location = vault.appendingPathComponent("Sketch.svg")
        let content = DrawingContent(strokeData: drawing.dataRepresentation(), canvasWidth: 760, background: .white)
        _ = try await DrawingFileService().save(content, format: .svg, to: location, expecting: .absent)
        await workspace.beginEditingDrawing(at: path)
        let request = try XCTUnwrap(workspace.drawingBeingEdited.request)
        workspace.drawingBeingEdited.request = nil // No editor is presented here.

        let rewritten = try await DrawingRecordingService().linkWriting(inDrawingAt: location, to: lecture)
        request.recordedWriting.fileWasRewritten(try XCTUnwrap(rewritten))
        request.recordedWriting.add(lecture)
        try await workspace.saveDrawing(content, format: .svg, for: request)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(DrawingMetadataReader.inkRecordings(atCoordinatedLocation: location), [lecture], "Though the content was made before the recording was saved.")

        try Data("<svg/>".utf8).write(to: location)
        do {
            try await workspace.saveDrawing(content, format: .svg, for: request)
            XCTFail("Another app's version is not overwritten.")
        } catch { XCTAssertEqual(error as? GraphiteError, .conflict) }
    }
}
#endif
