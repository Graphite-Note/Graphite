/**
 * File: ViewModeSwitchPlaceMacTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The Mac's switches between Live Preview, the reading view and Source keep the text read where it is on
 *              screen: in a long made-up note scrolled to its middle, into a line, to its end, and with a heading, a
 *              picture, a formula, a table, an embedded note, a callout and a list at its top, the window's pixels
 *              are read before and after each switch, in every direction.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import Vision
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Each switch of view keeps the first line read at the top of the pane where it was, within the reading of its
/// pixels (`allowedMovePoints`), and shows no frame with it at another place.
@MainActor
final class ViewModeSwitchPlaceMacTests: XCTestCase {
    /// Every direction: Live Preview to reading and back, to Source and back, reading to Source and back.
    static let switchSequence: [NoteViewMode] = [.reading, .livePreview, .source, .reading, .source, .livePreview]
    /// What reading the window's pixels moves a line by when nothing moved: up to 2.1 points between the editor's and
    /// the reading view's drawings of the same text on the same baseline, and 2.6 for a line of code that Live Preview
    /// and Source draw on the same row of pixels, the boxes the recognition gives differing.
    static let allowedMovePoints: CGFloat = 3
    /// How far below the pane's top a line's middle must be for the test to take it alone as the line read: a line cut by
    /// the top edge is read from the letters that show, a few points off, and the line below it is checked with it.
    static let cutLineMargin: CGFloat = 8

    func testAParagraphPartlyUnderTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "K140", distanceIntoLine: 7)
    }

    func testAHeadingAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "## Part 5", distanceIntoLine: -4)
    }

    func testTextUnderAPictureAcrossTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "![[Spectrum.png]]", distanceIntoLine: 120, occurrence: 2)
    }

    func testTextAroundAFormulaAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "x(t) = \\sum", distanceIntoLine: 0, occurrence: 2)
    }

    func testTextAroundATableAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "| Name | Value |", distanceIntoLine: 10, occurrence: 2)
    }

    func testTextAroundAnEmbeddedNoteAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "![[Sampling summary]]", distanceIntoLine: 10, occurrence: 2)
    }

    func testTextAroundACalloutAndCodeAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "> [!note]", distanceIntoLine: 10, occurrence: 2)
    }

    func testAListAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "- K", distanceIntoLine: 5, occurrence: 2)
    }

    func testTheNoteScrolledToItsEndStaysThrough() async throws {
        try await checkSwitches(scrolledTo: nil, distanceIntoLine: 0)
    }

    /// Scrolls Live Preview so the line holding `text` (its `occurrence`-th) is `distanceIntoLine` points above the
    /// pane's top, or to the note's end without a text, and switches through `switchSequence`.
    private func checkSwitches(scrolledTo text: String?, distanceIntoLine: CGFloat, occurrence: Int = 1,
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let window = try await ViewModeSwitchMacWindow.open(for: self)
        if let text {
            try await window.scrollEditor(to: text, occurrence: occurrence, distanceIntoLine: distanceIntoLine)
        } else {
            try await window.scrollEditorToEnd()
        }
        let readTop = window.readTop
        for mode in Self.switchSequence {
            let from = window.session.viewMode
            let before = try window.markerPositions()
            // The first line read below the pane's top, text the person reads in both views: the reading view draws a
            // table, a callout and code as blocks of their own size, and keeps the text after them still.
            let drawnOtherwise = ViewModeSwitchDemoVault.markersOutsideParagraphs
                .union(from == .reading || mode == .reading ? ViewModeSwitchDemoVault.markersInCode : [])
            let shownMarkers = before.filter { marker, y in y >= readTop && !drawnOtherwise.contains(marker) }
            let linesRead = Self.markersOfLinesRead(shownMarkers, readTop: readTop)
            guard !linesRead.isEmpty else {
                XCTFail("No line read at the top in \(from)", file: file, line: line)
                return
            }
            window.session.viewMode = mode
            // The first frames the switch draws, then the view settled: half a second without work on the main thread.
            var samples: [(moment: String, positions: [String: CGFloat])] = []
            for (moment, quietSteps) in [("first frames", 3), ("settled", 100)] {
                try await window.settle(quietSteps: quietSteps)
                samples.append((moment, try window.markerPositions()))
            }
            let failures = linesRead.compactMap { marker, yBefore in
                moveFailure(of: marker, from: yBefore, in: samples, through: "\(from) → \(mode)")
            }
            if failures.count == linesRead.count {
                XCTFail(failures.joined(separator: ", or "), file: file, line: line)
            }
        }
    }

    /// A marker of each line the test takes as the line read at the top, `readTop`, from the markers shown below it by
    /// the y of their line's middle: the first line, and with it the line below when the top edge cuts the first by a few
    /// points. The views take a line cut that much as read or not (NoteViewSwitchPlacement.isRead) and keep it or the
    /// next line still, the other moving by the views' different spacing; the test, whose place for the cut line is read
    /// off the letters that show, checks that one of the two stays. A line holds several markers on one row (K148g and
    /// K148z): the line below is the first marker on another row, not the second marker.
    static func markersOfLinesRead(_ shownMarkers: [String: CGFloat], readTop: CGFloat) -> [(marker: String, y: CGFloat)] {
        let markers: [(marker: String, y: CGFloat)] = shownMarkers.map { marker, y in (marker: marker, y: y) }
        let sorted = markers.sorted { (first: (marker: String, y: CGFloat), second: (marker: String, y: CGFloat)) -> Bool in
            first.y == second.y ? first.marker < second.marker : first.y < second.y
        }
        guard let first = sorted.first else { return [] }
        guard first.y < readTop + cutLineMargin, let lineBelow = sorted.first(where: { marker in marker.y > first.y + allowedMovePoints }) else {
            return [first]
        }
        return [first, lineBelow]
    }

    func testTheLineBelowACutLineIsTheNextRowNotTheNextMarkerOnTheSameRow() {
        let readTop: CGFloat = 52
        let cutLine = readTop + 5
        let shown: [String: CGFloat] = ["K148g": cutLine, "K148z": cutLine, "K149": cutLine + 53, "K151": cutLine + 285]
        XCTAssertEqual(Self.markersOfLinesRead(shown, readTop: readTop).map(\.marker), ["K148g", "K149"])
        // A line well below the top edge is the line read alone.
        let wellBelow = shown.mapValues { y in y + 2 * Self.cutLineMargin }
        XCTAssertEqual(Self.markersOfLinesRead(wellBelow, readTop: readTop).map(\.marker), ["K148g"])
        // A cut line alone on screen is checked alone.
        XCTAssertEqual(Self.markersOfLinesRead(["K148z": cutLine], readTop: readTop).map(\.marker), ["K148z"])
        XCTAssertTrue(Self.markersOfLinesRead([:], readTop: readTop).isEmpty)
    }

    /// A code block's fences are markup, which Live Preview draws smaller than Source: never the text kept still.
    func testACodeFenceIsNotTextTheSwitchKeepsStill() {
        for fence in ["```swift", "```", "~~~", "> ```python", ">  ~~~"] { XCTAssertTrue(EditorSwitchSpans.isCodeFence(fence), fence) }
        for text in ["let samples = 1", "K151 After the code.", "> K150 Inside the callout", "Use `code` here", "``inline``"] {
            XCTAssertFalse(EditorSwitchSpans.isCodeFence(text), text)
        }
    }

    /// Why `marker`, at `yBefore` before the switch, did not stay through it, nil when it stayed: shown where it was once
    /// the view settled, and in a frame before that where it was or not at all.
    private func moveFailure(of marker: String, from yBefore: CGFloat, in samples: [(moment: String, positions: [String: CGFloat])],
                             through switchName: String) -> String? {
        let report = samples.map { sample in
            "\(sample.moment): " + (sample.positions[marker].map { y in String(format: "%+.1f", y - yBefore) } ?? "not shown")
        }.joined(separator: ", ")
        guard let settled = samples.last?.positions[marker] else { return "\(marker) is shown after \(switchName) (\(report))" }
        guard abs(settled - yBefore) <= Self.allowedMovePoints else { return "\(marker) stays through \(switchName) (\(report))" }
        let seenElsewhere = samples.dropLast().contains { sample in
            sample.positions[marker].map { y in abs(y - yBefore) > Self.allowedMovePoints } ?? false
        }
        return seenElsewhere ? "\(marker) is not seen elsewhere first through \(switchName) (\(report))" : nil
    }
}

/// The window's root view over a small made-up vault with one long note in Live Preview.
@MainActor
struct ViewModeSwitchMacWindow {
    let workspace: WorkspaceModel
    let window: NSWindow
    let session: MarkdownSession
    nonisolated(unsafe) static var pictureNumber = 0

    /// - Parameter files: More of the vault's files, by path.
    static func open(for testCase: XCTestCase, showing notePath: String = ViewModeSwitchDemoVault.notePath,
                     addingFiles files: [String: Data] = [:]) async throws -> ViewModeSwitchMacWindow {
        let device = try IsolatedWorkspaceDevice.make(for: testCase)
        let vault = try TemporaryVault.make(prefix: "ViewModeSwitch", for: testCase)
        try ViewModeSwitchDemoVault.write(into: vault)
        for (path, data) in files { try vault.writeFile(path, data: data) }
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil("the vault's index is built", timeoutSeconds: 60) { workspace.hasCompletedIndexScan && !workspace.isIndexing }
        await workspace.open(try VaultPath(notePath), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .livePreview
        MacViewDrawing.drawLargeViewsWithoutTheMetalRenderer()
        let controller = NSHostingController(rootView: GraphiteRootView(workspace: workspace))
        controller.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1_200, height: 800))
        window.showInvisibly()
        testCase.addTeardownBlock { @MainActor in
            window.contentViewController = nil
            window.close()
        }
        var opened = ViewModeSwitchMacWindow(workspace: workspace, window: window, session: session)
        try await waitUntil("the editor is shown") { opened.editor != nil }
        try await opened.settle(quietSteps: 100)
        opened.paneFrame = opened.editorPaneFrame()
        if let scrollView = opened.editor?.enclosingScrollView {
            opened.readTop = opened.paneFrame.minY + Self.coveredTop(of: scrollView)
        }
        return opened
    }

    /// How much of the editor's top the window's bar covers: the text scrolls under it.
    static func coveredTop(of scrollView: NSScrollView) -> CGFloat {
        guard let window = scrollView.window else { return scrollView.contentInsets.top }
        let frameInWindow = scrollView.convert(scrollView.bounds, to: nil)
        return max(scrollView.contentInsets.top, frameInWindow.maxY - window.contentLayoutRect.maxY)
    }

    static func descendants(of view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }

    var editor: MarkdownMacTextView? {
        window.contentView.flatMap { content in Self.descendants(of: content).lazy.compactMap { view in view as? MarkdownMacTextView }.first }
    }

    /// The note's pane, where the editor or the reading view is, in the content view's flipped points: the editor's
    /// scroll view as the window opened.
    var paneFrame: CGRect = .zero

    private func editorPaneFrame() -> CGRect {
        guard let content = window.contentView, let scrollView = editor?.enclosingScrollView else { return .zero }
        let frame = scrollView.convert(scrollView.bounds, to: nil)
        return CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The pane's top as the person sees it, under the window's bar, in the content view's points from the top.
    var readTop: CGFloat = 0

    /// Scrolls the editor so the line holding the `occurrence`-th `text` starts `distanceIntoLine` points above the pane's
    /// top (below it for a negative distance).
    func scrollEditor(to text: String, occurrence: Int, distanceIntoLine: CGFloat) async throws {
        let textView = try XCTUnwrap(editor)
        let string = textView.string as NSString
        var location = NSNotFound
        var searchStart = 0
        for _ in 0..<occurrence {
            let found = string.range(of: text, range: NSRange(location: searchStart, length: string.length - searchStart))
            XCTAssertNotEqual(found.location, NSNotFound, "\(text) is in the note")
            location = found.location
            searchStart = found.location + found.length
        }
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        let textLocation = try XCTUnwrap(contentManager.location(contentManager.documentRange.location, offsetBy: location))
        textLayoutManager.ensureLayout(for: try XCTUnwrap(NSTextRange(location: contentManager.documentRange.location, end: textLocation)))
        let fragment = try XCTUnwrap(textLayoutManager.textLayoutFragment(for: textLocation))
        let lineTop = fragment.layoutFragmentFrame.minY + (fragment.textLineFragments.first?.typographicBounds.minY ?? 0)
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        let coveredTop = Self.coveredTop(of: scrollView)
        // The text view is as tall as its layout only once the viewport is laid out.
        textLayoutManager.textViewportLayoutController.layoutViewport()
        let clipView = scrollView.contentView
        clipView.scroll(to: NSPoint(x: 0, y: lineTop + textView.textContainerOrigin.y + distanceIntoLine - coveredTop))
        scrollView.reflectScrolledClipView(clipView)
        try await settle(quietSteps: 100)
    }

    /// Waits until the main thread has been quiet for `quietSteps` polls of 5 ms, the window laid out and drawn.
    func settle(quietSteps: Int) async throws {
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: quietSteps).measure {}
    }

    /// Scrolls the editor to the note's end, as far as it scrolls.
    func scrollEditorToEnd() async throws {
        let textView = try XCTUnwrap(editor)
        // Laid out to its end, so the text view is as tall as its text and the room below it, not TextKit's estimate.
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        textLayoutManager.ensureLayout(for: try XCTUnwrap(textLayoutManager.textContentManager?.documentRange))
        textLayoutManager.textViewportLayoutController.layoutViewport()
        textView.scrollToEndOfDocument(nil)
        try await settle(quietSteps: 60)
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        let clipView = scrollView.contentView
        clipView.scroll(to: NSPoint(x: 0, y: max(0, textView.frame.height - clipView.bounds.height)))
        scrollView.reflectScrolledClipView(clipView)
        try await settle(quietSteps: 100)
    }

    /// Each marker the pane draws, by the y of its middle in the content view's points from the top.
    func markerPositions() throws -> [String: CGFloat] { try markerPositions(in: picture()) }

    /// The window as it is drawn now.
    func picture() throws -> NSBitmapImageRep {
        let content = try XCTUnwrap(window.contentView)
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["GRAPHITE_SWITCH_PICTURES"] {
            ViewModeSwitchMacWindow.pictureNumber += 1
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("shot-\(ViewModeSwitchMacWindow.pictureNumber).png"))
        }
        return bitmap
    }

    /// The markers read in `bitmap`, a picture of the window.
    func markerPositions(in bitmap: NSBitmapImageRep) throws -> [String: CGFloat] {
        let content = try XCTUnwrap(window.contentView)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        // The reading view draws over a clear page: on clear pixels the recognition reads no text.
        let picture = try XCTUnwrap(bitmap.cgImage)
        let flattened = try XCTUnwrap(CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        flattened.setFillColor(.white)
        flattened.fill(CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        flattened.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        // Nothing above the pane's top is read: the reading view draws under the window's bar, which the editor does not,
        // and the bar is not in the picture.
        let pixelsPerPoint = CGFloat(picture.height) / content.bounds.height
        flattened.fill(CGRect(x: 0, y: CGFloat(picture.height) - readTop * pixelsPerPoint, width: CGFloat(picture.width), height: readTop * pixelsPerPoint))
        try VNImageRequestHandler(cgImage: try XCTUnwrap(flattened.makeImage())).perform([request])
        let size = content.bounds.size
        let pane = paneFrame
        var positions: [String: CGFloat] = [:]
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            var tokens: [(token: String, middle: CGPoint)] = []
            var searchStart = text.startIndex
            while let range = text.range(of: #"\bK\d{3}[a-z]?\b|Part \d+"#, options: .regularExpression, range: searchStart..<text.endIndex) {
                searchStart = range.upperBound
                // The token's middle, or the line's when the box of the token alone is not given: a line with a formula
                // in it is drawn taller in one view than in another.
                let box = (try? candidate.boundingBox(for: range)?.boundingBox) ?? observation.boundingBox
                tokens.append((String(text[range]), CGPoint(x: box.midX * size.width, y: (1 - box.midY) * size.height)))
            }
            // The boxes of the tokens of one line differ by up to 2 points: each token takes the line's median.
            let middles = tokens.map(\.middle.y).sorted()
            guard !middles.isEmpty else { continue }
            let lineMiddle = middles.count % 2 == 1 ? middles[middles.count / 2] : (middles[middles.count / 2 - 1] + middles[middles.count / 2]) / 2
            for (token, middle) in tokens where pane.contains(middle) {
                positions[token] = lineMiddle
            }
        }
        return positions
    }
}
#endif
