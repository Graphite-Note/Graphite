/**
 * File: ViewModeSwitchBlinkMacTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A switch between reading and writing on the Mac does not blink: every frame drawn from the click on shows
 *              the text read, where it was, with the pictures and PDFs beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ViewModeSwitchBlinkMacTests: XCTestCase {
    /// How long the frames after a switch are looked at: a blink the size of the one reported took 0.2 s.
    private static let watchedTime = Duration.milliseconds(700)

    func testTheTextReadIsInItsPlaceInEveryFrameOfASwitch() async throws {
        let window = try await ViewModeSwitchMacWindow.open(for: self)
        try await window.scrollEditor(to: "K140", occurrence: 1, distanceIntoLine: -20)
        for mode in [NoteViewMode.reading, .livePreview, .reading, .source, .reading, .livePreview] {
            let from = window.session.viewMode
            let before = try textRead(in: window)
            let frames = try await frames(of: window, switchingTo: mode)
            for (frameNumber, frame) in frames.enumerated() {
                let shown = try window.markerPositions(in: frame)
                guard ViewModeSwitchPlaceMacTests.lineRule.showsLinesRead(of: before, readTop: window.readTop, in: shown) else {
                    XCTFail("The text read moved or went in frame \(frameNumber) of \(frames.count), \(from) → \(mode): \(before) before, then \(shown)")
                    break
                }
            }
        }
    }

    func testAPictureIsInEveryFrameOfASwitch() async throws {
        let window = try await ViewModeSwitchMacWindow.open(for: self)
        try await window.scrollEditor(to: "![[Spectrum.png]]", occurrence: 2, distanceIntoLine: -120)
        for mode in [NoteViewMode.reading, .livePreview, .reading, .livePreview] {
            let from = window.session.viewMode
            let before = Self.pictureBandSamples(in: try window.picture())
            XCTAssertGreaterThan(before, 500, "The picture is on screen in \(from)")
            let samples = try await frames(of: window, switchingTo: mode).map(Self.pictureBandSamples)
            XCTAssertGreaterThan(try XCTUnwrap(samples.min()), before * 3 / 4, "The picture's band in each frame, \(before) before, \(from) → \(mode): \(samples)")
        }
    }

    func testAPDFsPageIsDrawnOnceItsViewIsShown() async throws {
        try await checkSwitches(showing: try XCTUnwrap(HighlightedLecturePDF.data()))
    }

    /// A page of 10,000 curves, which PDFKit takes longer to draw than the switch waits (0.9 s, 2026-12-25).
    func testAPDFSlowToDrawIsWaitedFor() async throws {
        try await checkSwitches(showing: try Self.paperSlowToDraw(curveCount: 10_000))
    }

    /// Switches a note that embeds `paper` there and back, twice. Its page is drawn as each view comes on screen, or the
    /// switch waited for it as long as it may (`NoteViewArrival.longestWaitForPictures`): the time PDFKit takes is the
    /// Mac's, and for minutes on 2026-12-25 it took longer than that for any page.
    private func checkSwitches(showing paper: Data) async throws {
        let note = "# Paper\n\nK100 Before the paper.\n\n![[Paper.pdf#height=300]]\n\nK101 After the paper.\n"
        let window = try await ViewModeSwitchMacWindow.open(for: self, showing: "Paper note.md",
                                                            addingFiles: ["Paper note.md": Data(note.utf8), "Paper.pdf": paper])
        let content = try XCTUnwrap(window.window.contentView)
        // PDFKit's pages are not in the pictures the window draws of itself, so the page views are asked.
        func isPageDrawn() -> Bool {
            ViewModeSwitchMacWindow.descendants(of: content).contains { view in (view as? PDFView).map(Self.isDrawn) ?? false }
        }
        try await waitUntil("the paper is drawn in Live Preview", timeoutSeconds: 60) { isPageDrawn() }
        let clock = ContinuousClock()
        for mode in [NoteViewMode.reading, .livePreview, .reading, .livePreview] {
            let from = window.session.viewMode, start = clock.now
            window.session.viewMode = mode
            XCTAssertNotNil(window.session.viewArrival.viewStillShown, "\(from) stays on screen")
            try await waitUntil("\(from) → \(mode) is over", pollingIntervalSeconds: 0.002) { window.session.viewArrival.viewStillShown == nil }
            let isDrawn = isPageDrawn(), waited = clock.now - start
            XCTAssertTrue(isDrawn || waited >= NoteViewArrival.longestWaitForPictures,
                          "The page is drawn as \(mode) comes on screen, or was waited for: \(waited)")
            try await waitUntil("the paper is drawn in \(mode)", timeoutSeconds: 60) { isPageDrawn() }
            try await window.settle(quietSteps: 40)
        }
    }

    /// A second click before the other view has come goes back to the one still shown, which never moves.
    func testSwitchingBackAtOnceKeepsTheViewStillShown() async throws {
        let window = try await ViewModeSwitchMacWindow.open(for: self)
        try await window.scrollEditor(to: "K140", occurrence: 1, distanceIntoLine: -20)
        let editor = try XCTUnwrap(window.editor), scrollOffset = editor.visibleRect.minY
        window.session.viewMode = .reading
        // One turn: the reading view is being built behind the editor.
        try await window.settle(quietSteps: 1)
        XCTAssertEqual(window.session.viewArrival.viewStillShown, .livePreview, "The reading view has not come yet")
        window.session.viewMode = .livePreview
        XCTAssertNil(window.session.viewArrival.viewStillShown)
        try await window.settle(quietSteps: 100)
        XCTAssertIdentical(window.editor, editor)
        XCTAssertEqual(editor.visibleRect.minY, scrollOffset, accuracy: 1)
        // The next switch starts from where the editor is.
        let before = try textRead(in: window)
        window.session.viewMode = .reading
        try await window.settle(quietSteps: 100)
        let after = try window.markerPositions()
        XCTAssertTrue(ViewModeSwitchPlaceMacTests.lineRule.showsLinesRead(of: before, readTop: window.readTop, in: after),
                      "The text read stays: \(before) before, then \(after)")
    }

    /// In the app the editor loses the keyboard as it is left, and hid the markup at the cursor again while it was still the
    /// page on screen: the text moved, and the reading view came a tenth of a second later.
    func testAnEditorBeingLeftKeepsTheMarkupAtTheCursorAsItIs() async throws {
        let window = try await ViewModeSwitchMacWindow.open(for: self)
        let editor = try XCTUnwrap(window.editor), coordinator = try XCTUnwrap(editor.keyCommandOwner)
        try putCursor(in: "c_k e^{j k", of: editor, in: window)
        try await window.scrollEditor(to: "$$", occurrence: 1, distanceIntoLine: -60)
        let before = try place(of: "After the formula", in: editor)
        window.session.viewMode = .reading
        window.window.makeFirstResponder(nil)
        var looks = 0
        try await waitUntil("the reading view has come", pollingIntervalSeconds: 0.002) {
            guard window.session.viewArrival.viewStillShown != nil else { return true }
            window.window.contentView?.layoutSubtreeIfNeeded()
            looks += 1
            XCTAssertEqual(try place(of: "After the formula", in: editor), before, accuracy: 1, "Look \(looks) at the editor being left")
            return false
        }
        XCTAssertGreaterThan(looks, 0)
        try await waitUntil("the editor has left the window") { editor.window == nil }
        XCTAssertFalse(coordinator.styling.revealsMarkupAtSelection, "Off screen, the formula is drawn again")
    }

    /// TextKit takes a line restyled above the screen for shorter than it is until it lays the line out.
    func testLosingTheKeyboardWithTheCursorAboveTheScreenKeepsTheTextInItsPlace() async throws {
        let window = try await ViewModeSwitchMacWindow.open(for: self)
        let editor = try XCTUnwrap(window.editor)
        try putCursor(in: "Signals and systems", of: editor, in: window)
        try await window.scrollEditor(to: "K140", occurrence: 1, distanceIntoLine: -20)
        let before = try place(of: "K140", in: editor)
        for hasKeyboard in [false, true, false] {
            window.window.makeFirstResponder(hasKeyboard ? editor : nil)
            try await window.settle(quietSteps: 40)
            XCTAssertEqual(try place(of: "K140", in: editor), before, accuracy: 1, "The note \(hasKeyboard ? "takes" : "loses") the keyboard")
        }
    }

    private func putCursor(in text: String, of editor: MarkdownMacTextView, in window: ViewModeSwitchMacWindow) throws {
        window.window.makeFirstResponder(editor)
        let range = (editor.string as NSString).range(of: text)
        XCTAssertNotEqual(range.location, NSNotFound)
        editor.setSelectedRange(NSRange(location: range.location + 1, length: 0))
        XCTAssertTrue(try XCTUnwrap(editor.keyCommandOwner).styling.revealsMarkupAtSelection)
    }

    /// How far below the top of the editor's view the paragraph with `text` starts.
    private func place(of text: String, in editor: MarkdownMacTextView) throws -> CGFloat {
        let layoutManager = try XCTUnwrap(editor.textLayoutManager), clipView = try XCTUnwrap(editor.enclosingScrollView?.contentView)
        let characterLocation = (editor.string as NSString).range(of: text).location
        let location = try XCTUnwrap(layoutManager.location(layoutManager.documentRange.location, offsetBy: characterLocation))
        return try XCTUnwrap(layoutManager.textLayoutFragment(for: location)).layoutFragmentFrame.minY + editor.textContainerOrigin.y - clipView.bounds.minY
    }

    /// The markers of the paragraphs on screen, which every view draws as text.
    private func textRead(in window: ViewModeSwitchMacWindow) throws -> [String: CGFloat] {
        let drawnOtherwise = ViewModeSwitchDemoVault.markersOutsideParagraphs.union(ViewModeSwitchDemoVault.markersInCode)
        return try window.markerPositions().filter { marker, y in y >= window.readTop && !drawnOtherwise.contains(marker) }
    }

    /// The window's pictures from the switch on, one after another, until some time after the view switched to has come.
    private func frames(of window: ViewModeSwitchMacWindow, switchingTo mode: NoteViewMode) async throws -> [NSBitmapImageRep] {
        let clock = ContinuousClock()
        window.session.viewMode = mode
        var frames: [NSBitmapImageRep] = [], endOfWatch = clock.now + Self.watchedTime
        try await waitUntil("the note shows \(mode) alone", pollingIntervalSeconds: 0.002) {
            frames.append(try window.picture())
            if window.session.viewArrival.viewStillShown != nil { endOfWatch = clock.now + Self.watchedTime }
            return clock.now >= endOfWatch
        }
        return frames
    }

    /// How many of the pixels looked at have the colour of the demo picture's darker band, which nothing else has.
    private static func pictureBandSamples(in bitmap: NSBitmapImageRep) -> Int {
        var count = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 8) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 8) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.95 else { continue }
                // Its red and blue differ by a quarter, on whatever display the window is drawn for; the page is grey and white.
                if color.blueComponent - color.redComponent > 0.2, color.blueComponent < 0.75 { count += 1 }
            }
        }
        return count
    }

    /// A made-up page of curves across all of it.
    private static func paperSlowToDraw(curveCount: Int) throws -> Data {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: data)), mediaBox: &page, nil))
        context.beginPDFPage(nil)
        context.setStrokeColor(CGColor(red: 0.2, green: 0.2, blue: 0.4, alpha: 0.5))
        func point(_ number: Int) -> CGPoint { CGPoint(x: CGFloat(number * 379 % 612), y: CGFloat(number * 523 % 792)) }
        for curve in 0..<curveCount {
            context.move(to: point(curve * 4))
            context.addCurve(to: point(curve * 4 + 1), control1: point(curve * 4 + 2), control2: point(curve * 4 + 3))
            context.strokePath()
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    private static func isDrawn(_ view: PDFView) -> Bool {
        func hasPicture(_ layer: CALayer) -> Bool { layer.contents != nil || (layer.sublayers ?? []).contains(where: hasPicture) }
        return view.documentView?.layer.map(hasPicture) ?? false
    }
}
#endif
