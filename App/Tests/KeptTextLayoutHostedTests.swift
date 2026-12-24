/**
 * File: KeptTextLayoutHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: What is drawn at the places of a text's runs (the background of code and tags, the area of its links) reads
 *              the text's layout when the text changes and not while it only moves (Textual patch 58), and its formulas are
 *              drawn as one shape from the same layout (Textual patch 61).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI
@testable import Textual

@MainActor
final class KeptTextLayoutHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// SwiftUI gives whoever reads a text's layout a new one in every frame the text moves in, so each link and each piece
    /// of code on screen had its text laid out again in every frame of a scroll and of a canvas being moved.
    func testATextThatOnlyMovesIsNotReadAgain() async throws {
        let readText = ReadText()
        let hosted = try show(ScrollView {
            VStack { ReadTextView(readText: readText); Color.clear.frame(height: 4_000) }
        })
        try await waitUntil("the text is read and kept") { readText.drawCount > 0 && readText.keepsItsLayout }
        let scrollView = try XCTUnwrap(Self.firstScrollView(in: hosted))
        let drawnBefore = readText.drawCount
        _ = await SteadyFrameWork.run(frames: 30) { frameNumber in scrollView.contentOffset.y = CGFloat(frameNumber + 1) }
        XCTAssertEqual(scrollView.contentOffset.y, 30, accuracy: 1, "The text was scrolled.")
        XCTAssertEqual(readText.drawCount, drawnBefore, "Nothing was read or drawn while the text only moved.")
    }

    func testATextIsReadAgainWhenItsWordsOrItsWidthChange() async throws {
        let readText = ReadText()
        _ = try show(ReadTextView(readText: readText))
        try await waitUntil("the text is read and kept") { readText.keepsItsLayout }
        XCTAssertEqual(readText.lineCount, 1)
        readText.width = 80
        try await waitUntil("the narrow text's lines are read") { readText.lineCount > 1 && readText.keepsItsLayout }
        readText.width = 300
        try await waitUntil("the wide text's line is read") { readText.lineCount == 1 && readText.keepsItsLayout }
        let drawnBefore = readText.drawCount
        readText.words = "Eleven words"
        try await waitUntil("a text as long as before is read") { readText.drawCount > drawnBefore && readText.keepsItsLayout }
    }

    /// The backgrounds stand where a text made at its present width and with its present words has them.
    func testCodeAndTagsKeepTheirBackgroundsWhenTheTextChanges() async throws {
        let root = try TemporaryVault.make(prefix: "KeptTextLayout", for: self).root
        let shown = ChangingText()
        _ = try show(ChangingTextView(shown: shown, root: root))
        let first = try await settledPicture()
        shown.width = 210
        let narrow = try await settledPicture(after: first)
        shown.markdown = ChangingText.otherMarkdown
        let other = try await settledPicture(after: narrow)
        _ = try show(ChangingTextView(shown: shown, root: root))
        let madeAnew = try await settledPicture()
        XCTAssertEqual(other, madeAnew, "A text that changed looks as one made with the same words and width.")
    }

    /// Each formula was a view of its own, with six more in it, that SwiftUI placed again in every frame of a scroll.
    func testPlainFormulasAreDrawnTogetherAsTheyWereAlone() async throws {
        try await checkFormulasDrawnTogether { formulas in
            let sentence = formulas.map { formula in "the value of $\(formula)$ and" }.joined(separator: " ")
            return "# A heading with $\(formulas[0])$\n\n\(sentence) then \(sentence) the end.\n\n- A point with $\(formulas[1])$ in it"
        }
    }

    /// A text's layout tells its places from the left. In a text that runs from right to left SwiftUI mirrors what is drawn
    /// over it, so the one shape of the formulas stood beside the room they have among the words.
    func testPlainFormulasStandInTheirRoomInTextFromRightToLeft() async throws {
        try await checkFormulasDrawnTogether { formulas in
            let sentence = formulas.map { formula in "القيمة $\(formula)$ ثم" }.joined(separator: " ")
            return "# عنوان مع $\(formulas[0])$\n\n\(sentence) وبعدها \(sentence) النهاية.\n\n- عنصر فيه $\(formulas[1])$ هنا"
        }
    }

    // MARK: Helpers

    /// Checks that a note's formulas, drawn as one shape, look as they do when each is a view of its own.
    private func checkFormulasDrawnTogether(in markdown: ([String]) -> String) async throws {
        let root = try TemporaryVault.make(prefix: "KeptTextLayout", for: self).root
        // A formula that names a color is a view of its own, and black by name is the text's color.
        let formulas = ["x_1^2", "\\frac{a}{b}", "\\sqrt{y_n}", "\\sum_{i=0}^{n}", "\\hat{\\beta}"]
        func picture(isDark: Bool, _ written: (String) -> String) async throws -> Data {
            let shown = ChangingText()
            shown.markdown = markdown(formulas.map(written))
            _ = try show(ChangingTextView(shown: shown, root: root))
            window?.overrideUserInterfaceStyle = isDark ? .dark : .light
            return try await settledPicture()
        }
        for isDark in [false, true] {
            let together = try await picture(isDark: isDark) { formula in formula }
            let alone = try await picture(isDark: isDark) { formula in "\\textcolor{black}{\(formula)}" }
            let nothing = try await picture(isDark: isDark) { formula in "\\phantom{\(formula)}" }
            let difference = try Self.differingShare(together, alone), ink = try Self.differingShare(alone, nothing)
            XCTAssertGreaterThan(ink, 0.001, "The formulas are drawn.")
            XCTAssertLessThan(difference, ink * 0.1, "Drawn together the formulas look as they do alone.")
        }
    }

    /// The share of pixels that differ by more than a quarter of the grey scale.
    private static func differingShare(_ first: Data, _ second: Data) throws -> Double {
        func grey(_ data: Data) throws -> [UInt8] {
            let picture = try XCTUnwrap(UIImage(data: data)?.cgImage)
            var pixels = [UInt8](repeating: 0, count: picture.width * picture.height)
            try pixels.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                                      bytesPerRow: picture.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
                context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
            }
            return pixels
        }
        let firstPixels = try grey(first), secondPixels = try grey(second)
        XCTAssertEqual(firstPixels.count, secondPixels.count)
        let differing = zip(firstPixels, secondPixels).count { first, second in abs(Int(first) - Int(second)) > 64 }
        return Double(differing) / Double(firstPixels.count)
    }

    private func show(_ view: some View) throws -> UIView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        let controller = UIHostingController(rootView: view)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return controller.view
    }

    /// The window's picture once two in a row are the same, and another than `earlierPicture`.
    private func settledPicture(after earlierPicture: Data? = nil) async throws -> Data {
        let window = try XCTUnwrap(window)
        var lastPicture: Data?, picture: Data?
        try await waitUntil("the text has settled") {
            lastPicture = picture
            picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }.pngData()
            return picture != nil && picture == lastPicture && picture != earlierPicture
        }
        return try XCTUnwrap(picture)
    }

    private static func firstScrollView(in root: UIView) -> UIScrollView? {
        if let scrollView = root as? UIScrollView { return scrollView }
        for subview in root.subviews { if let found = firstScrollView(in: subview) { return found } }
        return nil
    }
}

/// A text whose layout is read, and what was drawn from it.
@MainActor @Observable
private final class ReadText {
    var words = "Twelve words"
    var width: CGFloat = 300
    @ObservationIgnored let builder = ReadTextBuilder()
    @ObservationIgnored var drawCount = 0 { didSet { lastDrawing = .now } }
    @ObservationIgnored var lineCount = 0
    @ObservationIgnored private var lastDrawing = ContinuousClock.now

    /// Whether nothing was drawn for longer than a reading waits for the text's size to rest.
    var keepsItsLayout: Bool { ContinuousClock.now - lastDrawing > .milliseconds(500) }
}

private final class ReadTextBuilder {}

private struct ReadTextView: View {
    let readText: ReadText

    var body: some View {
        let mark = TextFragmentMark(builder: readText.builder, buildCount: readText.words.hashValue)
        Text.LayoutKey._delay { layouts in
            Text(readText.words + " that take more than one line when the text is narrow").background {
                KeptTextLayoutReader(layouts: layouts, mark: mark) { layout, _ in drawn(layout) }
            }
        }
        .font(.system(size: 9))
        .frame(width: readText.width)
    }

    private func drawn(_ layout: Text.Layout) -> Color {
        readText.drawCount += 1
        readText.lineCount = layout.count
        return .clear
    }
}

@MainActor @Observable
private final class ChangingText {
    static let otherMarkdown = "Now `code` comes sooner, then a #tag, a [[link]] and ==marked words== that end the text."
    var markdown = "The words before some `code`, a #tag and a [[link]], with ==marked words== at the end of the text."
    var width: CGFloat = 340
}

private struct ChangingTextView: View {
    let shown: ChangingText
    let root: URL

    var body: some View {
        ObsidianMarkdownText(markdown: shown.markdown, root: root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in })
            .frame(width: shown.width, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
#endif
