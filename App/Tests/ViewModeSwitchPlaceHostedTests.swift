/**
 * File: ViewModeSwitchPlaceHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: On the iPad and the iPhone, a switch between Live Preview, the reading view and Source keeps the line at
 *              the top of the note where it was, read from the window's pixels as the Mac's tests read it
 *              (ViewModeSwitchPlaceMacTests).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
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
    /// What reading the window's pixels moves a line by when nothing moved, as on the Mac.
    static let allowedMovePoints: CGFloat = 3
    /// How far below the pane's top a line's middle must be for the test to read it: a line cut by the top edge is read
    /// from the half of its letters that shows.
    static let cutLineMargin: CGFloat = 8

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
            guard let (marker, yBefore) = before.filter({ marker, y in y >= pane.readTop + Self.cutLineMargin && !drawnOtherwise.contains(marker) })
                .min(by: { first, second in first.value < second.value }) else {
                XCTFail("No line read at the top in \(from)", file: file, line: line)
                return
            }
            pane.session.viewMode = mode
            // The first frames the switch draws, then the view settled: half a second without work on the main thread.
            var samples: [(moment: String, y: CGFloat?)] = []
            for (moment, quietSteps) in [("first frames", 3), ("settled", 100)] {
                try await pane.settle(quietSteps: quietSteps)
                samples.append((moment, try pane.markerPositions()[marker]))
            }
            let report = samples.map { sample in "\(sample.moment): " + (sample.y.map { y in String(format: "%+.1f", y - yBefore) } ?? "not shown") }
                .joined(separator: ", ")
            let settled = try XCTUnwrap(samples.last?.y, "\(marker) is shown after \(from) → \(mode) (\(report))", file: file, line: line)
            XCTAssertEqual(settled, yBefore, accuracy: Self.allowedMovePoints, "\(marker) stays through \(from) → \(mode) (\(report))", file: file, line: line)
            for sample in samples.dropLast() {
                guard let y = sample.y else { continue }
                XCTAssertEqual(y, yBefore, accuracy: Self.allowedMovePoints, "\(marker) is not seen elsewhere first through \(from) → \(mode) (\(report))",
                               file: file, line: line)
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
        try await waitUntil("the vault's index is built", timeoutSeconds: 60) { workspace.hasCompletedIndexScan && !workspace.isIndexing }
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
    func markerPositions() throws -> [String: CGFloat] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let bounds = window.bounds
        let picture = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            window.drawHierarchy(in: bounds, afterScreenUpdates: true)
            // Nothing above the pane's top is read: the bars cover it.
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: bounds.width, height: readTop))
        }
        if let directory = ProcessInfo.processInfo.environment["GRAPHITE_SWITCH_PICTURES"] {
            Self.pictureNumber += 1
            try picture.pngData()?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("hosted-\(Self.pictureNumber).png"))
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: try XCTUnwrap(picture.cgImage)).perform([request])
        var positions: [String: CGFloat] = [:]
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            var middles: [CGFloat] = []
            var tokens: [String] = []
            var searchStart = text.startIndex
            while let range = text.range(of: #"\bK\d{3}[a-z]?\b|Part \d+"#, options: .regularExpression, range: searchStart..<text.endIndex) {
                searchStart = range.upperBound
                let box = (try? candidate.boundingBox(for: range)?.boundingBox) ?? observation.boundingBox
                middles.append((1 - box.midY) * bounds.height)
                tokens.append(String(text[range]))
            }
            // The boxes of the tokens of one line differ by up to 2 points: each token takes the line's median.
            let sorted = middles.sorted()
            guard !sorted.isEmpty else { continue }
            let lineMiddle = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            guard lineMiddle >= readTop else { continue }
            for token in tokens { positions[token] = lineMiddle }
        }
        return positions
    }

    nonisolated(unsafe) static var pictureNumber = 0
}
#endif
