/**
 * File: PictureNoteScrollingHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: Scrolling a note of 36 photos and screenshots of every shape, as large as a camera takes them, on the iPad
 *              and the iPhone: how far the text on screen moves by itself, how long pictures show blank, and late frames.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */
// arm64 only, as MainThreadProcessorTime is.
#if os(iOS) && arch(arm64)
import XCTest
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import GraphiteApple
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class PictureNoteScrollingHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// From the top to the end as a quick flick scrolls, 60 points a frame, then back up.
    func testFlickingThroughLivePreviewDownAndBackUp() async throws {
        let (editor, _) = try await openNote(named: "Flick", in: .livePreview)
        let down = await PictureScrollMeasurement(scrollView: editor, step: 60).run()
        report(down, "live-preview flick down")
        let up = await PictureScrollMeasurement(scrollView: editor, step: -60).run()
        report(up, "live-preview flick back up")
    }

    /// Read upwards from the end by a slow finger, no picture above having been on screen: every picture that comes in
    /// at the top is new, and what the finger holds is below it.
    func testReadingLivePreviewUpwardsFromItsEnd() async throws {
        let (editor, _) = try await openNote(named: "Upwards", in: .livePreview)
        for _ in 0..<12 {
            editor.contentOffset.y = PictureScrollMeasurement.furthestOffset(of: editor)
            try await settle(editor, seconds: 0.25)
        }
        let up = await PictureScrollMeasurement(scrollView: editor, step: -40).run()
        report(up, "live-preview upwards")
    }

    func testFlickingThroughTheReadingViewDownAndBackUp() async throws {
        let (scroller, _) = try await openNote(named: "Reading", in: .reading)
        let down = await PictureScrollMeasurement(scrollView: scroller, step: 60).run()
        report(down, "reading flick down")
        let up = await PictureScrollMeasurement(scrollView: scroller, step: -60).run()
        report(up, "reading flick back up")
    }

    /// Two photos on a line without a width: squares side by side on the iPhone, in rows on the iPad.
    func testFlickingThroughLinesOfPicturesDownAndBackUp() async throws {
        let (editor, _) = try await openNote(named: "Lines", in: .livePreview, asLinesOfTwo: true)
        report(await PictureScrollMeasurement(scrollView: editor, step: 60).run(), "live-preview lines down")
        report(await PictureScrollMeasurement(scrollView: editor, step: -60).run(), "live-preview lines back up")
    }

    func testFlickingThroughLinesOfPicturesInTheReadingView() async throws {
        let (scroller, _) = try await openNote(named: "Reading lines", in: .reading, asLinesOfTwo: true)
        report(await PictureScrollMeasurement(scrollView: scroller, step: 60).run(), "reading lines down")
        report(await PictureScrollMeasurement(scrollView: scroller, step: -60).run(), "reading lines back up")
    }

    private func report(_ measured: PictureScrollMeasurement.Result, _ scenario: String) {
        // A measurement that sees no pictures would find nothing wrong with them.
        XCTAssertGreaterThanOrEqual(measured.drawnPictures.count, 20, "\(scenario): the pictures were on screen")
        XCTAssertEqual(measured.jumps.filter { jump in jump > 2 }, [], "\(scenario): what is on screen moves with the finger alone")
        print("GRAPHITE-PICTURES \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") \(scenario): \(measured.summary)")
    }

    private func settle(_ view: UIView, seconds: Double) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        try await waitUntil("the window settled", timeoutSeconds: seconds + 20) { Date.now >= end }
    }

    // MARK: The note

    private func openNote(named name: String, in mode: NoteViewMode, asLinesOfTwo: Bool = false) async throws -> (UIScrollView, MarkdownSession) {
        let directory = try TemporaryVault.make(prefix: "PictureScrolling", for: self).root
        // Its own file names: the heights and pictures of an earlier test's note are kept by them.
        let text = try PictureScrollingNote.write(named: name, into: directory, asLinesOfTwo: asLinesOfTwo)
        try Data(text.utf8).write(to: directory.appendingPathComponent("Pictures.md"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: directory)
        let path = try VaultPath("Pictures.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = mode
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        // The first test of a run can start before a busy simulator has given the app its scene.
        func windowScene() -> UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first }
        try await waitUntil("the app has its window scene") { windowScene() != nil }
        let scene = try XCTUnwrap(windowScene())
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        let root: UIView = controller.view
        if mode == .reading {
            try await waitUntil("the reading view laid out its blocks") { session.readingPosition.hasLaidOutBlocks }
        } else {
            try await waitUntil("the note's editor is shown") { ReleaseVaultViews.noteTextView(in: root) != nil }
        }
        try await settle(root, seconds: 2)
        let scroller = mode == .reading ? try XCTUnwrap(ReleaseVaultScrolling.pageScroller(in: root)) : try XCTUnwrap(ReleaseVaultViews.noteTextView(in: root))
        return (scroller, session)
    }
}

/// A note of photos as a camera and a screen make them: upright and sideways 12-megapixel photos, screenshots, wide
/// drawings, one at a width, and lines of pictures side by side, each under a few lines of text.
private enum PictureScrollingNote {
    private enum Shape { case uprightPhoto, sidewaysPhoto, screenshot, wide }
    private static let shapes: [Shape] = [.uprightPhoto, .sidewaysPhoto, .screenshot, .uprightPhoto, .wide, .uprightPhoto]

    @MainActor static func write(named name: String, into directory: URL, asLinesOfTwo: Bool) throws -> String {
        var note = "# Photos\n\n"
        for number in 0..<36 {
            let shape = shapes[number % shapes.count], fileName = "\(name) \(number).\(fileExtension(of: number))"
            try picture(shape, number: number).write(to: directory.appendingPathComponent(fileName))
            note += "## Step \(number)\n\nWhat was done at step \(number), in a few words, so that there is text between the pictures "
                + "as in any note of a recipe, a trip or a lab. A second sentence makes the paragraph wrap.\n\n"
            switch number % 9 {
            case _ where asLinesOfTwo: note += number % 2 == 0 ? "" : "![[\(name) \(number - 1).\(fileExtension(of: number - 1))]] ![[\(fileName)]]\n\n"
            case 4: note += "![[\(fileName)|400]]\n\n"
            case 7: note += "![[\(fileName)|300]] ![[\(name) \(number - 1).jpg|300]]\n\n"
            default: note += "![[\(fileName)]]\n\n"
            }
        }
        return note
    }

    private static func fileExtension(of number: Int) -> String {
        switch shapes[number % shapes.count] {
        case .uprightPhoto, .sidewaysPhoto: "jpg"
        case .screenshot, .wide: "png"
        }
    }

    /// Each picture's file, made once for every test: encoding a dozen megapixels takes longer than the scroll.
    @MainActor private static var filesByNumber: [Int: Data] = [:]

    @MainActor private static func picture(_ shape: Shape, number: Int) throws -> Data {
        if let file = filesByNumber[number] { return file }
        let size: CGSize = switch shape {
        case .uprightPhoto, .sidewaysPhoto: CGSize(width: 4_032, height: 3_024)
        case .screenshot: CGSize(width: 1_179, height: 2_556)
        case .wide: CGSize(width: 2_400, height: 900)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            var generator = SystemRandomNumberGenerator()
            // Grain, so that the file is as large and as slow to decode as a photo is, not a few flat bands.
            for column in stride(from: 0, to: size.width, by: 24) {
                for row in stride(from: 0, to: size.height, by: 24) {
                    UIColor(hue: CGFloat(number) / 36, saturation: .random(in: 0.2...0.9, using: &generator),
                            brightness: .random(in: 0.4...1, using: &generator), alpha: 1).setFill()
                    context.fill(CGRect(x: column, y: row, width: 24, height: 24))
                }
            }
        }
        let isPhoto = shape == .uprightPhoto || shape == .sidewaysPhoto
        let type = isPhoto ? UTType.jpeg : UTType.png
        let file = NSMutableData()
        guard let pixels = image.cgImage, let destination = CGImageDestinationCreateWithData(file, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        // A camera held upright writes its picture sideways and says so (orientation 6).
        CGImageDestinationAddImage(destination, pixels, [kCGImagePropertyOrientation: shape == .uprightPhoto ? 6 : 1,
                                                         kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        filesByNumber[number] = file as Data
        return file as Data
    }
}

/// Scrolls by `step` points a frame until the end it goes to, and tells for each frame what a person would notice.
@MainActor
private final class PictureScrollMeasurement: NSObject {
    struct Result {
        var gaps: [CFTimeInterval] = []
        var processor: [CFTimeInterval] = []
        /// How far the paragraph or picture that moved farthest moved by itself in each frame, besides the scroll; nil
        /// where nothing on screen could be followed.
        var ownMoves: [CGFloat?] = []
        /// Pictures' rooms of which 40 points or more were on screen and more than half of that empty, by frame; nil in
        /// the reading view, whose rooms the text does not tell.
        var emptyRooms: [Int?] = []
        /// Pictures that appeared where 40 points or more of them had been on screen a frame before.
        var lateArrivals = 0
        var drawnPictures: Set<ObjectIdentifier> = []
        var peakMegabytes = 0.0

        var jumps: [CGFloat] { ownMoves.compactMap { move in move }.filter { move in move > 2 } }
        var framesWithAnEmptyRoom: Int { emptyRooms.compactMap { count in count }.filter { count in count > 0 }.count }

        var summary: String {
            func share(_ values: [Double], _ part: Double) -> Double { values.isEmpty ? 0 : values.sorted()[min(values.count - 1, Int(Double(values.count) * part))] * 1_000 }
            return "\(gaps.count) frames, \(drawnPictures.count) pictures drawn"
                + " | jumps \(jumps.count), largest \(Int(jumps.max() ?? 0)) pt, in all \(Int(jumps.reduce(0, +))) pt, not followed \(ownMoves.filter { move in move == nil }.count)"
                + " | frames with an empty picture \(emptyRooms.contains { count in count != nil } ? String(framesWithAnEmptyRoom) : "not measured"), late arrivals \(lateArrivals)"
                + " | late \(gaps.filter { gap in gap > 0.0177 }.count), over 25 ms \(gaps.filter { gap in gap > 0.025 }.count), longest \(Int(share(gaps, 1))) ms"
                + String(format: " | processor median %.1f, 95th %.1f, longest %.1f ms", share(processor, 0.5), share(processor, 0.95), share(processor, 1))
                + " over 8.3 ms \(processor.filter { time in time > 0.0083 }.count), over 16.7 ms \(processor.filter { time in time > 0.0167 }.count)"
                + " | peak \(Int(peakMegabytes)) MB"
        }
    }

    /// A paragraph TextKit has laid out: its place on the screen, and the room to the next one, which a picture's is in.
    private struct Paragraph {
        let start: Int
        let top: CGFloat
        let bottom: CGFloat
    }

    private struct DrawnPicture {
        let layer: ObjectIdentifier
        let image: ObjectIdentifier
        /// On the screen, the scroll view's own top being 0.
        let frame: CGRect
    }

    private let scrollView: UIScrollView
    private let step: CGFloat
    private var result = Result()
    private var displayLink: CADisplayLink?
    /// What the last commit sent to the screen. Read at a frame's start instead, the views can be between two layouts
    /// nobody sees.
    private var shown: (paragraphs: [Paragraph], pictures: [DrawnPicture])?
    private var commitObserver: CFRunLoopObserver?
    private var processorOfReadings: CFTimeInterval = 0
    private var previousTimestamp: CFTimeInterval?
    private var processorAtPreviousFrame: CFTimeInterval = 0
    /// Where the paragraphs and pictures on screen are to be in the next frame, by the scroll alone.
    private var expectedParagraphTops: [Int: CGFloat] = [:]
    private var expectedPictureTops: [ObjectIdentifier: CGFloat] = [:]
    private var previousMove: CGFloat = 0
    private var askedOffset: CGFloat = 0
    private var stillFrames = 0
    private var continuation: CheckedContinuation<Result, Never>?
    /// Keeps the images seen, so that no later one takes the address, and with it the identity, of one let go.
    private var seenImages: [ObjectIdentifier: AnyObject] = [:]

    init(scrollView: UIScrollView, step: CGFloat) {
        self.scrollView = scrollView
        self.step = step
    }

    static func furthestOffset(of scrollView: UIScrollView) -> CGFloat {
        max(-scrollView.adjustedContentInset.top, scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
    }

    func run() async -> Result {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            // Core Animation commits in an observer of the same moment, of order 2,000,000.
            let commitObserver = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 2_000_001) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.readScreen() }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), commitObserver, .commonModes)
            self.commitObserver = commitObserver
            let displayLink = CADisplayLink(target: self, selector: #selector(frame(_:)))
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
        }
    }

    private func readScreen() {
        let start = MainThreadProcessorTime.now()
        shown = (laidOutParagraphs(), drawnPictures())
        processorOfReadings += MainThreadProcessorTime.now() - start
    }

    @objc private func frame(_ link: CADisplayLink) {
        // What reading the screen took is not the app's.
        let processor = MainThreadProcessorTime.now() - processorOfReadings
        // On a busy Mac a second call can come before the last scroll was committed: the screen still shows the frame before it.
        guard let shown else { return }
        self.shown = nil
        let paragraphs = shown.paragraphs
        let pictures = shown.pictures
        // SwiftUI estimates how long the note is until its end is on screen, so the last step down can ask for more than is
        // left. The scroll then stops at the end, as under a finger, and nothing on screen moved but by it.
        let cutShort = step > 0 && scrollView.contentOffset.y >= Self.furthestOffset(of: scrollView) - 0.5 ? askedOffset - scrollView.contentOffset.y : 0
        if cutShort > 0, cutShort <= previousMove {
            expectedParagraphTops = expectedParagraphTops.mapValues { top in top + cutShort }
            expectedPictureTops = expectedPictureTops.mapValues { top in top + cutShort }
        }
        if let previousTimestamp {
            result.gaps.append(link.timestamp - previousTimestamp)
            result.processor.append(processor - processorAtPreviousFrame)
            result.ownMoves.append(largestOwnMove(paragraphs: paragraphs, pictures: pictures))
            result.emptyRooms.append(emptyRoomCount(paragraphs: paragraphs, pictures: pictures))
            result.lateArrivals += pictures.filter { picture in
                expectedPictureTops[picture.layer] == nil && visibleHeight(from: picture.frame.minY + previousMove, to: picture.frame.maxY + previousMove) >= 40
            }.count
            result.peakMegabytes = max(result.peakMegabytes, Self.footprintMegabytes())
        }
        result.drawnPictures.formUnion(pictures.map(\.image))
        previousTimestamp = link.timestamp
        let top = -scrollView.adjustedContentInset.top
        let next = min(max(scrollView.contentOffset.y + step, top), Self.furthestOffset(of: scrollView))
        // The end is the end once it has been for half a second: a picture that arrives there makes the note longer.
        stillFrames = abs(next - scrollView.contentOffset.y) < 0.5 ? stillFrames + 1 : 0
        if stillFrames > 30 || result.gaps.count > 1_500 {
            link.invalidate()
            displayLink = nil
            commitObserver.map(CFRunLoopObserverInvalidate)
            commitObserver = nil
            continuation?.resume(returning: result)
            continuation = nil
            return
        }
        let moved = next - scrollView.contentOffset.y
        expectedParagraphTops = Dictionary(uniqueKeysWithValues: paragraphs.map { paragraph in (paragraph.start, paragraph.top - moved) })
        expectedPictureTops = Dictionary(uniqueKeysWithValues: pictures.map { picture in (picture.layer, picture.frame.minY - moved) })
        previousMove = moved
        askedOffset = next
        scrollView.contentOffset.y = next
        processorOfReadings = 0
        processorAtPreviousFrame = MainThreadProcessorTime.now()
    }

    private func visibleHeight(from top: CGFloat, to bottom: CGFloat) -> CGFloat { min(bottom, scrollView.bounds.height) - max(top, 0) }

    // MARK: Live Preview's text

    /// The paragraphs from the top of the screen to its end. One TextKit has not laid out says it is at the note's start,
    /// so it is not one of them.
    private func laidOutParagraphs() -> [Paragraph] {
        guard let textView = scrollView as? MarkdownTextView, let layoutManager = textView.textLayoutManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange else { return [] }
        let textTop = textView.textContainerInset.top - textView.contentOffset.y
        var tops: [(start: Int, top: CGFloat, end: CGFloat)] = []
        layoutManager.enumerateTextLayoutFragments(from: viewport.location, options: []) { fragment in
            guard fragment.state == .layoutAvailable else { return false }
            let frame = fragment.layoutFragmentFrame.offsetBy(dx: 0, dy: textTop)
            tops.append((layoutManager.offset(from: layoutManager.documentRange.location, to: fragment.rangeInElement.location), frame.minY, frame.maxY))
            return frame.minY < textView.bounds.height
        }
        return tops.enumerated().map { index, paragraph in
            Paragraph(start: paragraph.start, top: paragraph.top, bottom: index + 1 < tops.count ? tops[index + 1].top : paragraph.end)
        }
    }

    private func largestOwnMove(paragraphs: [Paragraph], pictures: [DrawnPicture]) -> CGFloat? {
        let paragraphMoves = paragraphs.compactMap { paragraph in expectedParagraphTops[paragraph.start].map { top in abs(paragraph.top - top) } }
        let pictureMoves = pictures.compactMap { picture in expectedPictureTops[picture.layer].map { top in abs(picture.frame.minY - top) } }
        return (paragraphMoves + pictureMoves).max()
    }

    // MARK: Pictures

    /// The large images in the scroll view's layers. What TextKit and SwiftUI draw themselves is a backing store; SwiftUI
    /// gives a picture's layer an object of its own around the image, not a `CGImage`.
    private func drawnPictures() -> [DrawnPicture] {
        var pictures: [DrawnPicture] = []
        func look(at layer: CALayer) {
            guard !layer.isHidden, layer.opacity > 0.01 else { return }
            if layer.bounds.width >= 100, layer.bounds.height >= 60, let contents = layer.contents {
                let image = contents as AnyObject
                let kind = CFCopyTypeIDDescription(CFGetTypeID(image)) as String
                if kind != "CABackingStore" {
                    let frame = layer.convert(layer.bounds, to: scrollView.layer).offsetBy(dx: 0, dy: -scrollView.contentOffset.y)
                    if visibleHeight(from: frame.minY, to: frame.maxY) > 0 {
                        seenImages[ObjectIdentifier(image)] = image
                        pictures.append(DrawnPicture(layer: ObjectIdentifier(layer), image: ObjectIdentifier(image), frame: frame))
                    }
                }
            }
            layer.sublayers?.forEach(look)
        }
        look(at: scrollView.layer)
        return pictures
    }

    private func emptyRoomCount(paragraphs: [Paragraph], pictures: [DrawnPicture]) -> Int? {
        guard let textView = scrollView as? MarkdownTextView else { return nil }
        let text = textView.textStorage.mutableString
        return paragraphs.filter { paragraph in
            let room = visibleHeight(from: paragraph.top, to: paragraph.bottom)
            guard room >= 40, text.length >= paragraph.start + 3, text.substring(with: NSRange(location: paragraph.start, length: 3)) == "![[" else { return false }
            // A line's pictures can stand under each other, so what they cover together counts, once where they are side by side.
            var covered: CGFloat = 0, coveredTo = paragraph.top
            for frame in pictures.map(\.frame).sorted(by: { first, second in first.minY < second.minY }) where frame.maxY > coveredTo {
                covered += max(visibleHeight(from: max(frame.minY, coveredTo), to: min(frame.maxY, paragraph.bottom)), 0)
                coveredTo = min(frame.maxY, paragraph.bottom)
            }
            return covered < room / 2
        }.count
    }

    private static func footprintMegabytes() -> Double {
        var information = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &information) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return status == KERN_SUCCESS ? Double(information.phys_footprint) / 1_048_576 : 0
    }
}
#endif
