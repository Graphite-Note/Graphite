/**
 * File: MacPropertyAddPageLookTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The icon and the cover under the Mac's Add Property field, as the phone's Add Property sheet lists them:
 *              shown while the note has none, read from the panel's pixels, and the icon's chip clicked as a mouse clicks
 *              it. The cover's chip is a menu, which a test cannot open without a menu on screen, and a field Add Property
 *              made a frontmatter for closes in a window that cannot take the keyboard, as a test's cannot. Pictures are written when `GRAPHITE_PAGE_LOOK_PICTURES` names a folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import Vision
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPropertyAddPageLookTests: XCTestCase {
    private static let folderVariable = "GRAPHITE_PAGE_LOOK_PICTURES"
    private var windows: [NSWindow] = []

    /// What the panel asked of the note: the pickers opened and the properties written.
    private final class Recorder {
        var emojiPickerOpenings = 0
        var coverSources: [NoteCoverSource] = []
        var writtenProperties: [[NoteProperty]] = []
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    private func actions(recording recorder: Recorder) -> NoteAdditionActions {
        NoteAdditionActions(addEmoji: { recorder.emojiPickerOpenings += 1 }, addCover: { source in recorder.coverSources.append(source) },
                            removeCover: {}, addDetails: {})
    }

    /// The panel with Add Property's name field open, as Add Property under the title or in the ••• menu opens it.
    private func showAddingPanel(properties: [NoteProperty], pageLookActions: NoteAdditionActions?, recorder: Recorder) -> NSHostingView<some View> {
        let entry = PropertyEntryRequest()
        entry.requestName(madeFrontmatter: false)
        let panel = PropertiesPanel(properties: properties, update: { written in recorder.writtenProperties.append(written) },
                                    entry: entry, pageLookActions: pageLookActions)
            .padding(16)
            .frame(width: 560, height: 260, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
        let hosting = NSHostingView(rootView: panel)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { child in [child] + descendants(of: child) }
    }

    /// The texts the view draws, read from its pixels, with their frames in the view's points from its top left.
    private func drawnTexts(in view: NSView) throws -> [(text: String, frame: CGRect)] {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try XCTUnwrap(bitmap.cgImage)).perform([request])
        let size = view.bounds.size
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let box = observation.boundingBox
            return (text, CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height))
        }
    }

    private func savePicture(of view: NSView, named name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment[Self.folderVariable] else { return }
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent("mac-\(name).png"))
    }

    /// A mouse click at a point of a hosting view, sent through its window as AppKit delivers one.
    private func click(at point: CGPoint, in view: NSView) throws {
        let window = try XCTUnwrap(view.window)
        let location = view.convert(point, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    /// Whether a drawn text is `word`, after the symbol before it, which text recognition reads as a letter or a sign.
    private func isDrawnWord(_ text: String, _ word: String) -> Bool {
        text.split(separator: " ").last.map(String.init) == word
    }

    /// The frame of the first drawn text that is `word`, once it is drawn.
    private func frameOfDrawnWord(_ word: String, in view: NSView) async throws -> CGRect {
        var frame: CGRect?
        try await waitUntil("“\(word)” is drawn") {
            frame = try self.drawnTexts(in: view).first { drawn in self.isDrawnWord(drawn.text, word) }?.frame
            return frame != nil
        }
        return try XCTUnwrap(frame)
    }

    func testTheIconAndTheCoverStandUnderTheNameFieldAndTheIconsChipOpensItsPicker() async throws {
        try await TextRecognitionCapability.requireOnDeviceTextRecognition()
        let recorder = Recorder()
        let hosting = showAddingPanel(properties: [NoteProperty(key: "status", value: .text("done"))],
                                      pageLookActions: actions(recording: recorder), recorder: recorder)
        let iconFrame = try await frameOfDrawnWord("Icon", in: hosting)
        let coverFrame = try await frameOfDrawnWord("Cover", in: hosting)
        try savePicture(of: hosting, named: "add-property-icon-and-cover")
        XCTAssertEqual(iconFrame.midY, coverFrame.midY, accuracy: 4, "The two chips stand on one line under the field.")
        XCTAssertLessThan(iconFrame.minX, coverFrame.minX, "The icon first, as in the phone's sheet.")

        try click(at: CGPoint(x: iconFrame.midX, y: iconFrame.midY), in: hosting)
        try await waitUntil("the icon picker is asked for") { recorder.emojiPickerOpenings == 1 }
        try await waitUntil("the name field closes") { try !self.drawnTexts(in: hosting).contains { drawn in self.isDrawnWord(drawn.text, "Cover") } }
        XCTAssertEqual(recorder.coverSources, [])
    }

    func testANoteWithACoverIsOfferedOnlyTheIconAndOneThatDrawsNeitherIsOfferedNeither() async throws {
        try await TextRecognitionCapability.requireOnDeviceTextRecognition()
        let recorder = Recorder()
        let withCover = showAddingPanel(properties: [NoteProperty(key: "banner", value: .text("[[Sunset.png]]"))],
                                        pageLookActions: actions(recording: recorder), recorder: recorder)
        _ = try await frameOfDrawnWord("Icon", in: withCover)
        XCTAssertFalse(try drawnTexts(in: withCover).contains { drawn in isDrawnWord(drawn.text, "Cover") }, "The note has its cover.")

        let withoutPageLook = showAddingPanel(properties: [NoteProperty(key: "status", value: .text("done"))], pageLookActions: nil, recorder: recorder)
        _ = try await frameOfDrawnWord("Cancel", in: withoutPageLook)
        let drawn = try drawnTexts(in: withoutPageLook).map(\.text)
        XCTAssertFalse(drawn.contains { text in isDrawnWord(text, "Icon") || isDrawnWord(text, "Cover") },
                       "Where the note draws neither, neither is offered: \(drawn)")
    }
}
#endif
