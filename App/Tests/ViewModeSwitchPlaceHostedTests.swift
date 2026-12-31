/**
 * File: ViewModeSwitchPlaceHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: On the iPad and the iPhone, a switch between Live Preview, the reading view and Source keeps the line at
 *              the top of the note where it was, read from the window's pixels as the Mac's tests read it
 *              (ViewModeSwitchPlaceMacTests).
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import Vision
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class ViewModeSwitchPlaceHostedTests: XCTestCase {
    /// Every direction: Live Preview to reading and back, to Source and back, reading to Source and back.
    static let switchSequence: [NoteViewMode] = [.reading, .livePreview, .source, .reading, .source, .livePreview]
    /// How far a line may move: the views' baselines differ by a fraction of a point and are aligned to pixels, and half a
    /// pixel is read either way. The switches here move theirs by 1.2 points at most (2026-12-24).
    /// A line whose middle is within 8 points of the pane's top is cut by it: the view may keep it or the line below still.
    static let lineRule = ViewModeSwitchLineRule(allowedMovePoints: 2, cutLineMargin: 8)

    func testAParagraphPartlyUnderTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "K140", distanceIntoLine: 7)
    }

    func testTextUnderAPictureAcrossTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "![[Spectrum.png]]", distanceIntoLine: 120, occurrence: 2)
    }

    func testTextAroundACalloutAndCodeAtTheTopStaysThrough() async throws {
        try await checkSwitches(scrolledTo: "> [!note]", distanceIntoLine: 10, occurrence: 2)
    }

    func testTheNoteScrolledToItsEndStaysThrough() async throws {
        try await checkSwitches(scrolledTo: nil, distanceIntoLine: 0)
    }

    /// No frame on the way is blank or shows another part of the note, which the page did on the Mac (2026-12-24).
    func testTheTextReadIsInItsPlaceInEveryFrameOfASwitch() async throws {
        let pane = try await ViewModeSwitchHostedWindow.open(for: self)
        try await pane.scrollEditor(to: "K140", occurrence: 1, distanceIntoLine: -20)
        let clock = ContinuousClock()
        for mode in [NoteViewMode.reading, .livePreview, .reading, .source] {
            let from = pane.session.viewMode
            let drawnOtherwise = ViewModeSwitchDemoVault.markersOutsideParagraphs.union(ViewModeSwitchDemoVault.markersInCode)
            let before = try pane.markerPositions().filter { marker, y in y >= pane.readTop && !drawnOtherwise.contains(marker) }
            let start = clock.now
            pane.session.viewMode = mode
            var frames: [(time: Duration, picture: UIImage)] = []
            repeat {
                try await pane.settle(quietSteps: 1)
                frames.append((clock.now - start, try pane.picture(afterScreenUpdates: false)))
            } while clock.now - start < .milliseconds(700)
            for frame in frames {
                let shown = try pane.markerPositions(in: frame.picture)
                guard Self.lineRule.showsLinesRead(of: before, readTop: pane.readTop, in: shown) else {
                    XCTFail("The text read moved or went \(frame.time) after \(from) → \(mode), \(frames.count) frames: \(before) before, then \(shown)")
                    break
                }
            }
        }
    }

    /// The note grows above the text being read, as when it is typed in on another device or in another window. The reading
    /// view told of its paragraphs where they had been in the note before, and the editor went to other text (HUNT-1842).
    func testTextAddedAboveWhileReadingLeavesTheLineReadThroughTheSwitch() async throws {
        let pane = try await ViewModeSwitchHostedWindow.open(for: self)
        try await pane.scrollEditor(to: "K140", occurrence: 1, distanceIntoLine: -20)
        pane.session.viewMode = .reading
        try await pane.settle(quietSteps: 100)
        let shortParagraph = "K101 A short paragraph."
        XCTAssertTrue(pane.session.text.contains(shortParagraph))
        let addedText = String(repeating: " Words added above the text being read.", count: 20)
        let lastBlockOffset = try XCTUnwrap(pane.session.readingPosition.blockLocations.last?.noteOffset)
        pane.session.takeTextMadeElsewhere(pane.session.text.replacingOccurrences(of: shortParagraph, with: shortParagraph + addedText))
        // The reading view waits for a pause in the changes before it draws them.
        try await waitUntil("the reading view shows the added text") {
            pane.session.readingPosition.blockLocations.last?.noteOffset == lastBlockOffset + addedText.utf16.count
        }
        try await pane.settle(quietSteps: 100)

        let drawnOtherwise = ViewModeSwitchDemoVault.markersOutsideParagraphs.union(ViewModeSwitchDemoVault.markersInCode)
        let before = try pane.markerPositions().filter { marker, y in y >= pane.readTop && !drawnOtherwise.contains(marker) }
        pane.session.viewMode = .livePreview
        try await pane.settle(quietSteps: 100)
        let after = try pane.markerPositions()
        XCTAssertTrue(Self.lineRule.showsLinesRead(of: before, readTop: pane.readTop, in: after), "\(before) before, then \(after)")
    }

    /// A switch back to the same text took over the deadline of the switch before it, long passed: the first block to take
    /// another height ended the hold, and moved the text being read.
    func testASwitchToTheTextOfAnEarlierSwitchHoldsItForItsOwnSecond() async throws {
        let pane = try await ViewModeSwitchHostedWindow.open(for: self)
        try await pane.scrollEditor(to: "K140", occurrence: 1, distanceIntoLine: -20)
        let textView = try XCTUnwrap(pane.editor), coordinator = try XCTUnwrap(textView.delegate as? NativeMarkdownEditor.Coordinator)
        let snapshot = try XCTUnwrap(coordinator.switchSnapshot(of: textView, .paragraphs))
        let start = coordinator.switchClock.now
        coordinator.shownTextHold = EditorShownTextHold(snapshot: snapshot, granularity: .paragraphs, deadline: start - .seconds(5),
                                                        scrollOffset: textView.contentOffset.y)
        coordinator.pendingJump = .keepingShownText(snapshot, .paragraphs)
        coordinator.performPendingJumpIfReady(in: textView)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(coordinator.shownTextHold).deadline, start + EditorShownTextHold.duration)
    }

    /// Scrolls Live Preview so the line holding `text` (its `occurrence`-th) is `distanceIntoLine` points above the
    /// pane's top, or to the note's end without a text, and switches through `switchSequence`.
    private func checkSwitches(scrolledTo text: String?, distanceIntoLine: CGFloat, occurrence: Int = 1,
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let pane = try await ViewModeSwitchHostedWindow.open(for: self)
        if let text {
            try await pane.scrollEditor(to: text, occurrence: occurrence, distanceIntoLine: distanceIntoLine)
        } else {
            try await pane.scrollEditorToEnd()
        }
        for mode in Self.switchSequence {
            let from = pane.session.viewMode
            let before = try pane.markerPositions()
            let drawnOtherwise = ViewModeSwitchDemoVault.markersOutsideParagraphs
                .union(from == .reading || mode == .reading ? ViewModeSwitchDemoVault.markersInCode : [])
            let shownMarkers = before.filter { marker, y in y >= pane.readTop && !drawnOtherwise.contains(marker) }
            let linesRead = Self.lineRule.linesRead(shownMarkers, readTop: pane.readTop)
            guard !linesRead.isEmpty else {
                XCTFail("No line read at the top in \(from)", file: file, line: line)
                return
            }
            pane.session.viewMode = mode
            // The first frames the switch draws, then the view settled: half a second without work on the main thread.
            var samples: [(moment: String, positions: [String: CGFloat])] = []
            for (moment, quietSteps) in [("first frames", 3), ("settled", 100)] {
                try await pane.settle(quietSteps: quietSteps)
                samples.append((moment, try pane.markerPositions()))
            }
            let failures = linesRead.compactMap { marker, yBefore in
                Self.lineRule.moveFailure(of: marker, from: yBefore, in: samples, through: "\(from) → \(mode)")
            }
            if failures.count == linesRead.count {
                XCTFail(failures.joined(separator: ", or "), file: file, line: line)
            }
        }
    }
}

/// The app's root view over the small made-up vault of the view switching tests, its long note in Live Preview.
@MainActor
struct ViewModeSwitchHostedWindow {
    let workspace: WorkspaceModel
    let window: UIWindow
    let session: MarkdownSession
    /// The pane's top as the person sees it, under the bars, in the window's points.
    let readTop: CGFloat

    static func open(for testCase: XCTestCase) async throws -> ViewModeSwitchHostedWindow {
        let device = try IsolatedWorkspaceDevice.make(for: testCase)
        let vault = try TemporaryVault.make(prefix: "ViewModeSwitch", for: testCase)
        try ViewModeSwitchDemoVault.write(into: vault)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil("the vault's index is built", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.open(try VaultPath(ViewModeSwitchDemoVault.notePath), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .livePreview
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: testCase)
        try await waitUntil("the editor is shown") { ReleaseVaultViews.noteTextView(in: window) != nil }
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 100).measure {}
        let textView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: window))
        let visibleTop = textView.convert(CGPoint(x: 0, y: textView.contentOffset.y + textView.adjustedContentInset.top), to: window).y
        return ViewModeSwitchHostedWindow(workspace: workspace, window: window, session: session, readTop: visibleTop)
    }

    var editor: UITextView? { ReleaseVaultViews.noteTextView(in: window) }

    /// Scrolls the editor so the line holding the `occurrence`-th `text` starts `distanceIntoLine` points above the pane's
    /// top.
    func scrollEditor(to text: String, occurrence: Int, distanceIntoLine: CGFloat) async throws {
        let textView = try XCTUnwrap(editor)
        let string = textView.text as NSString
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
        textLayoutManager.textViewportLayoutController.layoutViewport()
        let fragment = try XCTUnwrap(textLayoutManager.textLayoutFragment(for: textLocation))
        let lineTop = fragment.layoutFragmentFrame.minY + (fragment.textLineFragments.first?.typographicBounds.minY ?? 0)
        textView.setContentOffset(CGPoint(x: 0, y: lineTop + textView.textContainerInset.top + distanceIntoLine - textView.adjustedContentInset.top),
                                  animated: false)
        try await settle(quietSteps: 100)
    }

    /// Waits until the main thread has been quiet for `quietSteps` polls of 5 ms, the window laid out.
    func settle(quietSteps: Int) async throws {
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: quietSteps).measure {}
    }

    /// Scrolls the editor to the note's end, as far as it scrolls.
    func scrollEditorToEnd() async throws {
        let textView = try XCTUnwrap(editor)
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        textLayoutManager.ensureLayout(for: try XCTUnwrap(textLayoutManager.textContentManager?.documentRange))
        textLayoutManager.textViewportLayoutController.layoutViewport()
        textView.layoutIfNeeded()
        // As far as a finger scrolls it: the laid out text and the room below it. The content size can be TextKit's
        // larger estimate, past the end.
        let contentHeight = textLayoutManager.usageBoundsForTextContainer.maxY + textView.textContainerInset.top + textView.textContainerInset.bottom
        let bottom = max(-textView.adjustedContentInset.top, contentHeight + textView.adjustedContentInset.bottom - textView.bounds.height)
        textView.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        try await settle(quietSteps: 100)
    }

    /// Each marker the pane draws, by the y of its line's middle in the window's points, below `readTop`.
    func markerPositions() throws -> [String: CGFloat] { try markerPositions(in: picture(afterScreenUpdates: true)) }

    /// The window: as it will be drawn next, or as it is on screen now.
    func picture(afterScreenUpdates: Bool) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let bounds = window.bounds
        let picture = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            window.drawHierarchy(in: bounds, afterScreenUpdates: afterScreenUpdates)
            // Nothing above the pane's top is read: the bars cover it.
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: bounds.width, height: readTop))
        }
        if let directory = ProcessInfo.processInfo.environment["GRAPHITE_SWITCH_PICTURES"] {
            Self.pictureNumber += 1
            try picture.pngData()?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("hosted-\(Self.pictureNumber).png"))
        }
        return picture
    }

    /// The markers read in `picture`, a picture of the window.
    func markerPositions(in picture: UIImage) throws -> [String: CGFloat] {
        // The line read stands in the strip under the top edge, which is read again on its own at twice the size: in the
        // whole window's picture a line of one short word, a paragraph's last, was missed 7 times of 128, and the line
        // below it taken for the one read; in the enlarged strip never (drawn pages, iOS 27.2 simulator, 2026-12-25).
        let stripRows = try Self.markerRows(in: Self.enlargedStrip(of: picture, from: readTop))
            .map { row in (markers: row.markers, middle: row.middle + readTop) }
            .filter { row in row.middle < readTop + Self.stripHeight - Self.lineCutByStripMargin }
        let windowRows = try Self.markerRows(in: picture).filter { row in
            row.middle >= readTop && !stripRows.contains { stripRow in abs(stripRow.middle - row.middle) < Self.sameRowPoints }
        }
        var positions: [String: CGFloat] = [:]
        for row in windowRows + stripRows {
            for marker in row.markers { positions[marker] = row.middle }
        }
        return positions
    }

    /// The strip under the pane's top read on its own: four lines of text.
    private static let stripHeight: CGFloat = 100
    /// A line whose middle is this near the strip's bottom can be cut by it, and is read from the whole picture.
    private static let lineCutByStripMargin: CGFloat = 14
    /// Two readings of one line place its middle nearer than this. The next line is a line's height away.
    private static let sameRowPoints: CGFloat = 8

    /// The strip of `picture` that begins `top` points down, drawn at twice its size in pixels.
    private static func enlargedStrip(of picture: UIImage, from top: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = picture.scale * 2
        let size = CGSize(width: picture.size.width, height: stripHeight)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            picture.draw(at: CGPoint(x: 0, y: -top))
        }
    }

    /// The markers text recognition reads in `picture`, line by line, with the y of the line's middle in the picture's points.
    private static func markerRows(in picture: UIImage) throws -> [(markers: [String], middle: CGFloat)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try XCTUnwrap(picture.cgImage)).perform([request])
        let ink = try XCTUnwrap(PictureInk(picture))
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string
            var middles: [CGFloat] = []
            var markers: [String] = []
            var searchStart = text.startIndex
            while let range = text.range(of: #"\bK\d{3}[a-z]?\b|Part \d+"#, options: .regularExpression, range: searchStart..<text.endIndex) {
                searchStart = range.upperBound
                let box = (try? candidate.boundingBox(for: range)?.boundingBox) ?? observation.boundingBox
                middles.append(ink.middle(ofTokenIn: box) ?? (1 - box.midY) * picture.size.height)
                markers.append(String(text[range]))
            }
            // The boxes of the markers of one line differ by up to 2 points: each marker takes the line's median.
            let sorted = middles.sorted()
            guard !sorted.isEmpty else { return nil }
            let middle = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            return (markers, middle)
        }
    }

    nonisolated(unsafe) static var pictureNumber = 0
}

/// Where the letters of a picture stand, to half a point. The box text recognition gives for a line reaches up to 3 points
/// further one time than another: at the note's end a row 0.3 points lower was read 3.2 points lower (2026-12-24). It says
/// where a marker is, and the marker's own pixels say how high it stands.
private struct PictureInk {
    /// How much darker than the paper beside it a pixel of a letter is, of 255.
    private static let darkness = 90
    private let brightness: [UInt8]
    private let width: Int
    private let height: Int
    private let scale: CGFloat

    init?(_ picture: UIImage) {
        guard let image = picture.cgImage else { return nil }
        width = image.width
        height = image.height
        scale = picture.scale
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard isDrawn else { return nil }
        brightness = pixels
    }

    /// The middle, in points from the picture's top, of the letters in `box`, a token's box as Vision gives it (a fraction
    /// of the picture, from its bottom). A marker is capitals and digits, which all reach from the line to the capitals'
    /// height. Nil where the box holds no line of letters with paper above and below it.
    func middle(ofTokenIn box: CGRect) -> CGFloat? {
        // Without its ends, where a neighbouring sign may stand.
        let columns = box.insetBy(dx: box.width * 0.1, dy: 0)
        let firstColumn = max(0, Int(columns.minX * CGFloat(width)))
        let lastColumn = min(width - 1, Int(columns.maxX * CGFloat(width)))
        let middleRow = Int((1 - box.midY) * CGFloat(height))
        guard firstColumn < lastColumn, (0..<height).contains(middleRow) else { return nil }
        func hasInk(_ row: Int) -> Bool {
            let pixels = brightness[(row * width + firstColumn)...(row * width + lastColumn)]
            return Int(pixels.max() ?? 0) - Int(pixels.min() ?? 0) > Self.darkness
        }
        guard hasInk(middleRow) else { return nil }
        let reach = Int(box.height * CGFloat(height))
        guard let paperAbove = stride(from: middleRow, through: max(0, middleRow - reach), by: -1).first(where: { row in !hasInk(row) }),
              let paperBelow = stride(from: middleRow, through: min(height - 1, middleRow + reach), by: 1).first(where: { row in !hasInk(row) }) else { return nil }
        return CGFloat(paperAbove + 1 + paperBelow) / 2 / scale
    }
}
#endif
