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
 * Version: 0.3
 * Date: 29/12/2026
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

    /// The panel as a note shows it, with the properties its header draws left out.
    private func showPanel(properties: [NoteProperty], hiddenKeys: Set<String>) -> NSHostingView<some View> {
        let panel = PropertiesPanel(properties: properties, update: { _ in }, hiddenKeys: hiddenKeys)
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

    /// The panel of a note with one property, `course: EE`, "EE-202" typed over its value and its field not left.
    private func typeInAProperty(of blockViews: RenderedBlockViewsOfNote, recorder: Recorder) async throws -> NSWindow {
        let window = try await showPropertyPanel(of: blockViews, recorder: recorder)
        let valueField = try XCTUnwrap(editableValueField(in: try XCTUnwrap(window.contentView)))
        XCTAssertTrue(window.makeFirstResponder(valueField))
        try await waitUntil("The row hears that its field has the keyboard") { !blockViews.openFieldCommits.isEmpty }
        let editor = try XCTUnwrap(valueField.currentEditor() as? NSTextView)
        editor.insertText("EE-202", replacementRange: NSRange(location: 0, length: 2))
        return window
    }

    private func editableValueField(in view: NSView) -> NSTextField? {
        descendants(of: view).compactMap { descendant in descendant as? NSTextField }.first { field in field.isEditable && field.stringValue == "EE" }
    }

    /// The panel of a note with one property, `course: EE`, once its value's field shows.
    private func showPropertyPanel(of blockViews: RenderedBlockViewsOfNote, recorder: Recorder) async throws -> NSWindow {
        let panel = PropertiesPanel(properties: [NoteProperty(key: "course", value: .text("EE"))],
                                    update: { written in recorder.writtenProperties.append(written) })
            .environment(\.noteBlockViews, blockViews)
            .frame(width: 560, height: 260, alignment: .topLeading)
        let hosting = NSHostingView(rootView: panel)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)
        hosting.layoutSubtreeIfNeeded()
        try await waitUntil("The value's field shows") { editableValueField(in: hosting) != nil }
        return window
    }

    /// ⌘E, another file in the tab and ⌘W take the panel away without leaving the field.
    func testAValueBeingTypedIsWrittenWhenThePanelGoes() async throws {
        let recorder = Recorder()
        let blockViews = RenderedBlockViewsOfNote()
        let window = try await typeInAProperty(of: blockViews, recorder: recorder)
        XCTAssertEqual(recorder.writtenProperties, [], "Not while it is typed.")
        window.contentView = NSView()
        try await waitUntil("The value is written") { !recorder.writtenProperties.isEmpty }
        XCTAssertEqual(recorder.writtenProperties.last, [NoteProperty(key: "course", value: .text("EE-202"))])
        XCTAssertTrue(blockViews.openFieldCommits.isEmpty, "Nothing is left to write.")
    }

    /// A tab's save before it closes, or before Graphite quits, takes the value in with its field still open.
    func testATabsSaveWritesTheValueBeingTyped() async throws {
        let recorder = Recorder()
        let blockViews = RenderedBlockViewsOfNote()
        _ = try await typeInAProperty(of: blockViews, recorder: recorder)
        blockViews.commitOpenFields()
        XCTAssertEqual(recorder.writtenProperties.last, [NoteProperty(key: "course", value: .text("EE-202"))])
    }

    /// A property's name being typed over goes the way of its value: it is written as the note leaves the tab.
    func testATabsSaveWritesTheNameBeingTyped() async throws {
        let recorder = Recorder()
        let blockViews = RenderedBlockViewsOfNote()
        let window = try await showPropertyPanel(of: blockViews, recorder: recorder)
        let hosting = try XCTUnwrap(window.contentView)
        let valueField = try XCTUnwrap(editableValueField(in: hosting))
        // The name stands left of its value, after the type's icon.
        let valueFrame = valueField.convert(valueField.bounds, to: hosting)
        try click(at: CGPoint(x: PropertyRow.iconWidth + 9 + 12, y: valueFrame.midY), in: hosting)
        try await waitUntil("The name's field has the keyboard") { (window.firstResponder as? NSTextView)?.string == "course" && !blockViews.openFieldCommits.isEmpty }
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("subject", replacementRange: NSRange(location: 0, length: 6))
        XCTAssertEqual(recorder.writtenProperties, [], "Not while it is typed.")
        blockViews.commitOpenFields()
        XCTAssertEqual(recorder.writtenProperties, [[NoteProperty(key: "subject", value: .text("EE"))]])
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { child in [child] + descendants(of: child) }
    }

    /// The words the view draws, read from its pixels, with their frames in the view's points from its top left. Word by word, as text
    /// recognition reads the two chips now as two texts and now as one, "• Icon • Cover".
    private func drawnWords(in view: NSView) throws -> [(text: String, frame: CGRect)] {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try XCTUnwrap(bitmap.cgImage)).perform([request])
        let size = view.bounds.size
        return try (request.results ?? []).compactMap { observation in observation.topCandidates(1).first }.flatMap { line in
            try line.string.split(separator: " ").compactMap { word in
                guard let box = try line.boundingBox(for: word.startIndex..<word.endIndex)?.boundingBox else { return nil }
                return (String(word), CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                                             width: box.width * size.width, height: box.height * size.height))
            }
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

    /// The frame of the first drawn `word`, once it is drawn.
    private func frameOfDrawnWord(_ word: String, in view: NSView) async throws -> CGRect {
        var frame: CGRect?
        try await waitUntil("“\(word)” is drawn") {
            frame = try self.drawnWords(in: view).first { drawn in drawn.text == word }?.frame
            return frame != nil
        }
        return try XCTUnwrap(frame)
    }

    func testTheIconAndTheCoverStandUnderTheNameFieldAndTheIconsChipOpensItsPicker() async throws {
        try await TextRecognitionCapability.requireOnDeviceTextRecognition()
        let recorder = Recorder()
        let hosting = showAddingPanel(properties: [NoteProperty(key: "status", value: .text("done"))],
                                      pageLookActions: actions(recording: recorder), recorder: recorder)
        // The field's prompt, "Property name", can be read once the field no longer fades in over Add Property.
        _ = try await frameOfDrawnWord("name", in: hosting)
        let iconFrame = try await frameOfDrawnWord("Icon", in: hosting)
        let coverFrame = try await frameOfDrawnWord("Banner", in: hosting)
        try savePicture(of: hosting, named: "add-property-icon-and-cover")
        XCTAssertEqual(iconFrame.midY, coverFrame.midY, accuracy: 4, "The two chips stand on one line under the field.")
        XCTAssertLessThan(iconFrame.minX, coverFrame.minX, "The icon first, as in the phone's sheet.")

        try click(at: CGPoint(x: iconFrame.midX, y: iconFrame.midY), in: hosting)
        try await waitUntil("the icon picker is asked for") { recorder.emojiPickerOpenings == 1 }
        try await waitUntil("the name field closes") { try !self.drawnWords(in: hosting).contains { drawn in drawn.text == "Banner" } }
        XCTAssertEqual(recorder.coverSources, [])
    }

    func testANoteWithACoverIsOfferedOnlyTheIconAndOneThatDrawsNeitherIsOfferedNeither() async throws {
        try await TextRecognitionCapability.requireOnDeviceTextRecognition()
        let recorder = Recorder()
        let withCover = showAddingPanel(properties: [NoteProperty(key: "banner", value: .text("[[Sunset.png]]"))],
                                        pageLookActions: actions(recording: recorder), recorder: recorder)
        _ = try await frameOfDrawnWord("Icon", in: withCover)
        XCTAssertFalse(try drawnWords(in: withCover).contains { drawn in drawn.text == "Banner" }, "The note has its cover.")

        let withoutPageLook = showAddingPanel(properties: [NoteProperty(key: "status", value: .text("done"))], pageLookActions: nil, recorder: recorder)
        _ = try await frameOfDrawnWord("Cancel", in: withoutPageLook)
        let drawn = try drawnWords(in: withoutPageLook).map(\.text)
        XCTAssertFalse(drawn.contains { text in text == "Icon" || text == "Banner" },
                       "Where the note draws neither, neither is offered: \(drawn)")
    }

    /// The guide's front page has only its icon and its cover, which its header draws: "Properties 0" stood above its title
    /// on the iPad, and an empty "Properties" on the Mac (2026-12-23).
    func testANoteWithOnlyAnIconAndACoverHasNoHeadingOverNothing() async throws {
        try await TextRecognitionCapability.requireOnDeviceTextRecognition()
        let pageLook = [NoteProperty(key: "icon", value: .text("👋")), NoteProperty(key: "banner", value: .text("[[Sunset.png]]"))]
        let onlyPageLook = showPanel(properties: pageLook, hiddenKeys: ["icon", "banner"])
        _ = try await frameOfDrawnWord("Property", in: onlyPageLook)
        XCTAssertFalse(try drawnWords(in: onlyPageLook).contains { drawn in drawn.text.hasPrefix("Properties") }, "Nothing is listed, so nothing is headed.")

        let withStatus = showPanel(properties: pageLook + [NoteProperty(key: "status", value: .text("done"))], hiddenKeys: ["icon", "banner"])
        _ = try await frameOfDrawnWord("Properties", in: withStatus)
    }
}
#endif
