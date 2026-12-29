/**
 * File: WorkspaceRecordedDrawingsTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Drawings written on while a window records, closed, open, renamed, recovered or in another vault: they name the
 *              recording once it is saved and keep naming it when it moves. No microphone is opened and nothing is played.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import CoreGraphics
import Foundation
import PencilKit
import XCTest
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

@MainActor
final class WorkspaceRecordedDrawingsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private var recorded: RecordedWritingTestBed { RecordedWritingTestBed(testCase: self, testBed: testBed) }

    override func tearDown() async throws { testBed.tearDown() }

    private func strokeData(writtenAt seconds: [Double?]) -> Data {
        PKDrawing(strokes: seconds.enumerated().map { index, seconds in InkReplayTestNotebook.stroke(y: 100 + Double(index) * 50, at: seconds) }).dataRepresentation()
    }

    /// A drawing's file with strokes of the made-up recording's times, or from before it. The editor's own save is iOS code.
    @discardableResult
    private func saveDrawing(_ name: String, writtenAt seconds: [Double?], recordings: [InkRecording] = [], in vault: URL) throws -> URL {
        let location = vault.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload = DrawingPayload(width: 760, height: 200, background: .white, strokes: strokeData(writtenAt: seconds), inkRecordings: recordings)
        let picture = VectorDrawing(size: CGSize(width: 760, height: 200), background: .white, shapes: [])
        let fileData = switch try XCTUnwrap(DrawingFormat(fileExtension: location.pathExtension)) {
        case .svg: try SVGDrawingFile.encode(picture, payload: payload)
        case .pdf: try PDFDrawingFile.encode(picture, payload: payload)
        case .png: try GraphitePNG.encode(imageData: try pixel(), drawing: payload)
        }
        try fileData.write(to: location)
        return location
    }

    private func pixel() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage()))
    }

    private func recordings(of name: String, in vault: URL) -> [InkRecording] {
        DrawingMetadataReader.inkRecordings(atCoordinatedLocation: vault.appendingPathComponent(name))
    }

    private func recordingNames(of name: String, in vault: URL) -> [String] { recordings(of: name, in: vault).map(\.name) }

    private func editorRequest(for name: String, in vault: URL) throws -> DrawingEditorRequest {
        let location = vault.appendingPathComponent(name), format = try XCTUnwrap(DrawingFormat(fileExtension: location.pathExtension))
        let payload = try XCTUnwrap(DrawingMetadataReader.readMetadata(Data(contentsOf: location), format: format).payload)
        return DrawingEditorRequest(target: .existingDrawing(path: try VaultPath(name), location: location, revision: try FileRevision.read(location)), title: name,
                                    initialStrokeData: payload.strokes, canvasWidth: payload.width, background: .white, format: format,
                                    recordedWriting: DrawingRecordedWriting(recordings: payload.inkRecordings))
    }

    // MARK: Once the recording is saved

    func testClosedDrawingsOfEveryFormatNameTheRecordingSavedInAnotherWindow() async throws {
        let vault = try testBed.makeVault(files: ["Notes.md": "# Notes"]), otherVault = try testBed.makeVault(files: [:])
        let windows = try await recorded.makeWindows(on: [vault, vault, otherVault])
        try await recorded.record(in: windows[0])
        for name in ["Sketch.png", "Sketch.svg", "Sketch.pdf"] { windows[1].drawingWasWrittenOn(at: try saveDrawing(name, writtenAt: [nil, 5], in: vault)) }
        windows[1].drawingWasWrittenOn(at: try saveDrawing("Undone.svg", writtenAt: [nil], in: vault))
        windows[2].drawingWasWrittenOn(at: try saveDrawing("Elsewhere.svg", writtenAt: [5], in: otherVault))
        let undone = try Data(contentsOf: vault.appendingPathComponent("Undone.svg"))
        try await recorded.stopAndSave(in: windows[0])

        XCTAssertNil(windows[0].errorMessage)
        for name in ["Sketch.png", "Sketch.svg", "Sketch.pdf"] {
            let recording = try XCTUnwrap(recordings(of: name, in: vault).first, name)
            XCTAssertEqual(recording.file?.rawValue, "Lecture.m4a", name)
            XCTAssertEqual(recording.seconds(ofWritingAt: RecordedWritingTestBed.date(5)), 5, name)
        }
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Undone.svg")), undone, "Writing taken back names nothing, and the file is left alone.")
        XCTAssertEqual(recordings(of: "Elsewhere.svg", in: otherVault), [])
    }

    /// The drawing was saved during the recording and is open, with writing that is not saved yet.
    func testAnOpenDrawingIsGivenTheRecordingAndSavesOverTheVersionThatNamesIt() async throws {
        let vault = try testBed.makeVault(files: [:])
        let windows = try await recorded.makeWindows(on: [vault, vault])
        try await recorded.record(in: windows[0])
        let location = try saveDrawing("Sketch.svg", writtenAt: [5], in: vault)
        windows[1].drawingWasWrittenOn(at: location)
        let request = try editorRequest(for: "Sketch.svg", in: vault), openedRevision = try FileRevision.read(location)
        windows[1].drawingBeingEdited.request = request
        try await recorded.stopAndSave(in: windows[0])

        XCTAssertNil(windows[0].errorMessage)
        XCTAssertEqual(request.recordedWriting.recordings.map(\.name), ["Lecture"])
        XCTAssertEqual(recordingNames(of: "Sketch.svg", in: vault), ["Lecture"])
        XCTAssertNotEqual(try FileRevision.read(location), openedRevision)
        XCTAssertEqual(request.recordedWriting.currentRevision(of: openedRevision), try FileRevision.read(location), "The editor's save meets no conflict.")
        let draft = DrawingEditorDraft(request: request, vaultIdentifier: UUID())
        XCTAssertEqual(draft.target, .existingDrawing(path: try VaultPath("Sketch.svg"), revision: try FileRevision.read(location)))

        // Another app's version is none of Graphite's own.
        try Data("<svg/>".utf8).write(to: location)
        XCTAssertNotEqual(request.recordedWriting.currentRevision(of: openedRevision), try FileRevision.read(location))
        windows[1].drawingBeingEdited.request = nil
    }

    func testANewDrawingWithoutAFileIsGivenTheRecordingAndOneOfAnotherVaultIsNot() async throws {
        let vault = try testBed.makeVault(files: [:]), otherVault = try testBed.makeVault(files: [:])
        let windows = try await recorded.makeWindows(on: [vault, otherVault])
        var requests: [DrawingEditorRequest] = []
        for window in windows {
            let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                               title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .png)
            window.drawingBeingEdited.request = request
            requests.append(request)
        }
        try await recorded.record(in: windows[0])
        try await recorded.stopAndSave(in: windows[0])
        XCTAssertNil(windows[0].errorMessage)
        XCTAssertEqual(requests.map { request in request.recordedWriting.recordings.map(\.name) }, [["Lecture"], []])
        for window in windows { window.drawingBeingEdited.request = nil }
    }

    /// The editor saved the drawing and closed after the recording's manifest was taken.
    func testADrawingSavedWhileTheRecordingIsTakenInIsNamedToo() async throws {
        let vault = try testBed.makeVault(files: [:])
        let window = try await recorded.makeWindows(on: [vault])[0]
        let location = try saveDrawing("Sketch.svg", writtenAt: [5], in: vault)
        let recordedWriting = DrawingRecordedWriting()
        recordedWriting.savedLocation = location
        let recording = InkRecording(address: "obsidian://open?vault=Studies&file=Lecture.m4a", start: InkReplayTestNotebook.recordingStart, lengthSeconds: 60)
        let outcome = await window.linkDrawings(at: [], openDrawings: [OpenDrawing(openedLocation: nil, recordedWriting: recordedWriting)], to: recording,
                                                vaultRoot: vault, waitsForDownloads: false)
        XCTAssertEqual(outcome.written, [try VaultPath("Sketch.svg")])
        XCTAssertEqual(outcome.problems, [])
        XCTAssertEqual(recordings(of: "Sketch.svg", in: vault), [recording])
    }

    func testADrawingRenamedDuringTheRecordingIsNamedAndADeletedOneIsPassedOver() async throws {
        let vault = try testBed.makeVault(files: ["Notes.md": "# Notes"])
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await recorded.record(in: window)
        for name in ["Course/Sketch.svg", "Course/Scrap.svg"] { window.drawingWasWrittenOn(at: try saveDrawing(name, writtenAt: [5], in: vault)) }
        // A rename waits for the vault to have been read, as links to the drawing are looked up in it.
        try await waitUntil("the vault has been read") { window.indexScan.hasFinished }
        _ = await window.move(try VaultPath("Course/Sketch.svg"), to: try VaultPath("Course/Waves.svg"))
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Course/Scrap.svg"))
        try await recorded.stopAndSave(in: window)
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(recordingNames(of: "Course/Waves.svg", in: vault), ["Lecture"])
    }

    func testADrawingThatCannotBeWrittenIsTold() async throws {
        let vault = try testBed.makeVault(files: [:])
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await recorded.record(in: window)
        window.drawingWasWrittenOn(at: try saveDrawing("Course/Sketch.svg", writtenAt: [5], in: vault))
        let folder = vault.appendingPathComponent("Course").path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) } // So the vault can be removed.
        try await recorded.stopAndSave(in: window)
        XCTAssertTrue(try XCTUnwrap(window.errorMessage).contains("Sketch.svg"))
        XCTAssertEqual(recordingNames(of: "Course/Sketch.svg", in: vault), [])
    }

    /// Graphite ended while it recorded: the manifest knows the drawing.
    func testARecordingRecoveredAfterACrashIsNamedToo() async throws {
        let vault = try testBed.makeVault(files: [:])
        let window = try await recorded.makeWindows(on: [vault])[0]
        try saveDrawing("Sketch.png", writtenAt: [nil, 40], in: vault)
        let recoveryFolder = try TemporaryVault.make(prefix: "RecordedWritingRecovery", for: self).root
        window.recording.recoveryFolderLocation = { recoveryFolder }
        let media = try recorded.makeSilence(in: recoveryFolder)
        var stretches = RecordingStretches()
        stretches.begin(at: RecordedWritingTestBed.date(0), fileSeconds: 0)
        try RecordingRecoveryFolder.write(RecordingRecoveryManifest(vaultIdentifier: window.currentVaultIdentifier, destinationPath: "Lecture.m4a", notePath: nil,
                                                                    startedAt: RecordedWritingTestBed.date(0), stretches: stretches,
                                                                    writtenDrawingPaths: ["Sketch.png"]), for: media)
        window.checkForUnfinishedRecordings()
        await window.recover(try XCTUnwrap(window.recordingRecoveryOffers.current))
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(recordingNames(of: "Sketch.png", in: vault), ["Lecture"])
    }

    // MARK: When the recording moves

    func testRenamingARecordingIsFollowedByClosedAndOpenDrawings() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Contents.md": "# Contents\n", "Lecture.m4a": "no sound"])
        let address = try XCTUnwrap(SectionLink(filePath: try VaultPath("Lecture.m4a")).openingURL(inVaultNamed: vault.lastPathComponent)).absoluteString
        let lecture = InkRecording(address: address, start: InkReplayTestNotebook.recordingStart, lengthSeconds: 60)
        let names = ["Closed.png", "Closed.pdf", "Open.svg"]
        for name in names { try saveDrawing(name, writtenAt: [5], recordings: [lecture], in: vault) }
        await workspace.refreshIndexAndRecordChange(for: try names.map { name in try VaultPath(name) })
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        workspace.vaultSettings.updatesLinksAutomatically = true
        let request = try editorRequest(for: "Open.svg", in: vault), openedRevision = try FileRevision.read(vault.appendingPathComponent("Open.svg"))
        workspace.drawingBeingEdited.request = request

        await workspace.rename(try VaultPath("Lecture.m4a"), to: "Week 3")

        XCTAssertNil(workspace.errorMessage)
        for name in names { XCTAssertEqual(recordings(of: name, in: vault).map { recording in recording.file?.rawValue }, ["Week 3.m4a"], name) }
        XCTAssertEqual(request.recordedWriting.recordings.map(\.name), ["Week 3"])
        XCTAssertEqual(request.recordedWriting.currentRevision(of: openedRevision), try FileRevision.read(vault.appendingPathComponent("Open.svg")))
        workspace.drawingBeingEdited.request = nil
    }
}
