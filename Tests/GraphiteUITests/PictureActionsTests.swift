/**
 * File: PictureActionsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: What a picture of a note offers and does: its commands and their wording, a ⌘-click to a tab, the
 *              menu its text link gives, a rendered block's menu, and the buttons shown while the pointer rests on it.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 26/12/2026
 */

#if os(macOS)
import AppKit
#endif
import XCTest
import SwiftUI
import Textual
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The commands of a picture shown in a note (Zoom In, Open in New Tab, the other side), declared
/// once in `PictureCommand` and run through `ReadingImageActions`, wherever the picture is drawn.
@MainActor
final class PictureActionsTests: XCTestCase {
    // XCTest makes a new test case for each test, so each starts with these empty.
    private var zoomedPaths: [VaultPath] = []
    private var openedPictures: [(VaultPath, GraphiteUI.TabPlacement)] = []

    private func actions(withTabs: Bool = true) -> ReadingImageActions {
        ReadingImageActions(providerIdentity: ObjectIdentifier(self), viewImage: { [weak self] path in self?.zoomedPaths.append(path) }, editDrawing: nil,
                            tabOpening: withTabs ? PictureTabOpening(open: { [weak self] path, placement in self?.openedPictures.append((path, placement)) },
                                                                     otherSideTitle: "Open to the Right") : nil)
    }

    private func zoomLink(_ rawPath: String) throws -> URL {
        try XCTUnwrap(GraphiteOpenLink.zoomedImageLink(path: try VaultPath(rawPath)))
    }

    func testAPictureOffersZoomingAndTheTabsInMenuOrderWithTheWindowsWording() throws {
        let picture = try VaultPath("Figures/Scan.png")
        XCTAssertEqual(actions(withTabs: false).offeredCommands(for: picture), [.zoomIn], "Without tabs a picture only zooms.")
        let tabbed = actions()
        XCTAssertEqual(tabbed.offeredCommands(for: picture), [.zoomIn, .openInNewTab, .openOnOtherSide])
        XCTAssertEqual(tabbed.offeredCommands(for: picture).map(tabbed.title(of:)), ["Zoom In", "Open in New Tab", "Open to the Right"])
        XCTAssertEqual(PictureCommand.openInNewTab.systemImage, VaultEntryAction.openInNewTab.systemImage, "The file tree's wording and symbol, declared once.")
        XCTAssertEqual(PictureCommand.hoverButtons, [.zoomIn, .openInNewTab])
    }

    /// The iPhone's and the iPad's: every menu of a picture, beside a line, in a text and in a rendered block, has Save Image
    /// to Photos after the tabs, but not for an SVG file, which Photos does not take.
    func testWhereTheDeviceSavesToPhotosAPicturesMenusOfferItExceptForAnSVG() throws {
        var savedPaths: [VaultPath] = []
        var saving = actions()
        saving.saveToPhotos = { path in savedPaths.append(path) }
        XCTAssertNotEqual(saving, actions(), "Views that read the actions are told that saving came.")
        let photo = try VaultPath("Figures/Scan.png"), diagram = try VaultPath("Figures/Chart.svg")
        XCTAssertEqual(saving.offeredCommands(for: photo), [.zoomIn, .openInNewTab, .openOnOtherSide, .saveToPhotos])
        XCTAssertEqual(saving.offeredCommands(for: diagram), [.zoomIn, .openInNewTab, .openOnOtherSide])

        let blockItems = saving.blockMenuItems(for: ZoomablePictureFrame(path: photo, frame: .zero))
        XCTAssertEqual(blockItems.map(\.title), ["Zoom In", "Open in New Tab", "Open to the Right", "Save Image to Photos"])
        blockItems.last?.action?()
        let textItems = saving.textLinkInteractions().menuItems(try zoomLink("Figures/Scan.png"))
        XCTAssertEqual(textItems.last?.title, "Save Image to Photos")
        textItems.last?.action()
        XCTAssertEqual(savedPaths, [photo, photo])
    }

    func testEachCommandZoomsOrOpensThePictureInItsPlace() throws {
        let picture = try VaultPath("Figures/Scan.png")
        let tabbed = actions()
        tabbed.perform(.zoomIn, on: picture)
        tabbed.perform(.openInNewTab, on: picture)
        tabbed.perform(.openOnOtherSide, on: picture)
        XCTAssertEqual(zoomedPaths, [picture])
        XCTAssertEqual(openedPictures.map(\.0), [picture, picture])
        XCTAssertEqual(openedPictures.map(\.1), [.newTab, .otherGroup])
    }

    func testACommandClickOpensWhereALinkWouldAndAPlainClickIsLeftToZoom() throws {
        XCTAssertNil(PictureTabOpening.placement(forClickWith: []))
        XCTAssertNil(PictureTabOpening.placement(forClickWith: .shift))
        XCTAssertEqual(PictureTabOpening.placement(forClickWith: .command), .newTab)
        XCTAssertEqual(PictureTabOpening.placement(forClickWith: [.command, .option]), .otherGroup)
        XCTAssertEqual(PictureTabOpening.placement(forClickWith: [.command, .option, .shift]), .newWindow)

        let picture = try VaultPath("Scan.png")
        XCTAssertFalse(actions().open(picture, clickedWith: []), "A plain click zooms.")
        XCTAssertFalse(actions(withTabs: false).open(picture, clickedWith: .command), "Without tabs ⌘-click zooms too.")
        XCTAssertTrue(actions().open(picture, clickedWith: .command))
        XCTAssertEqual(openedPictures.map(\.1), [.newTab])
    }

    #if os(macOS)
    /// A click on a picture on a line of its own: its gesture tells only that ⌘ is held, so the other keys are read as it ends.
    func testAClickOnAPictureOfItsOwnOpensWhereTheKeysHeldSay() async throws {
        var heldKeys: NSEvent.ModifierFlags = []
        let getter = try XCTUnwrap(class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.modifierFlags)))
        let answersHeldKeys: @convention(block) (AnyObject) -> UInt = { _ in heldKeys.rawValue }
        let systemsAnswer = method_setImplementation(getter, imp_implementationWithBlock(answersHeldKeys))
        defer { method_setImplementation(getter, systemsAnswer) }

        let context = try XCTUnwrap(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let path = try VaultPath("Scan.png")
        let picture = EmbeddedImageView(image: try XCTUnwrap(context.makeImage()), aspectRatio: 1, displayWidth: 200, edit: nil,
                                        view: { [weak self] in self?.zoomedPaths.append(path) }, path: path, tabOpening: actions().tabOpening)
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: picture.frame(width: 300, height: 300))
        window.showInvisibly()
        // A click into a window without the keyboard is taken only by a view that asks for it.
        window.claimsKeyboard = true
        window.becomeKey()
        window.contentView?.layoutSubtreeIfNeeded()

        let clicks: [(keys: NSEvent.ModifierFlags, placement: GraphiteUI.TabPlacement?)] = [
            ([], nil), (.command, .newTab), ([.command, .option], .otherGroup), ([.command, .option, .shift], .newWindow), (.option, nil)
        ]
        for click in clicks {
            zoomedPaths = []
            openedPictures = []
            heldKeys = click.keys
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: 150, y: 150), modifierFlags: click.keys,
                                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            try await waitUntil("the click with \(click.keys.rawValue) held", timeoutSeconds: 10) { !zoomedPaths.isEmpty || !openedPictures.isEmpty }
            XCTAssertEqual(openedPictures.map(\.1), click.placement.map { placement in [placement] } ?? [], "Held: \(click.keys.rawValue)")
            XCTAssertEqual(zoomedPaths.count, click.placement == nil ? 1 : 0, "Held: \(click.keys.rawValue)")
        }
    }
    #endif

    /// A picture inside text links to its zoom; the text's link gives it the picture's menu and
    /// ⌘-click. A note link, a web address and a web image (which has no zoom link) get neither.
    func testThePictureLinkOfATextHasThePicturesMenuAndOtherLinksHaveNone() throws {
        let interactions = actions().textLinkInteractions()
        let link = try zoomLink("Figures/Scan 2) final.png")
        let items = interactions.menuItems(link)
        XCTAssertEqual(items.map(\.title), ["Zoom In", "Open in New Tab", "Open to the Right"])
        XCTAssertEqual(items.map(\.systemImage), [PictureCommand.zoomIn, .openInNewTab, .openOnOtherSide].map(\.systemImage))
        items[1].action()
        XCTAssertEqual(openedPictures.map(\.0), [try VaultPath("Figures/Scan 2) final.png")])
        XCTAssertEqual(openedPictures.map(\.1), [.newTab])
        items[0].action()
        XCTAssertEqual(zoomedPaths, [try VaultPath("Figures/Scan 2) final.png")])

        let noteLink = try XCTUnwrap(URL(string: GraphiteOpenLink.markdownDestination(target: "Lecture")))
        let webPage = try XCTUnwrap(URL(string: "https://example.com/chart.png"))
        for otherLink in [noteLink, webPage] {
            XCTAssertEqual(interactions.menuItems(otherLink).count, 0, "\(otherLink) keeps the text's menu")
            XCTAssertFalse(interactions.openWithModifiers(otherLink, .command), "\(otherLink) is followed as it is")
        }
        XCTAssertTrue(interactions.openWithModifiers(link, .command))
        XCTAssertFalse(interactions.openWithModifiers(link, []))
        XCTAssertEqual(openedPictures.count, 2)

        XCTAssertEqual(actions().textLinkInteractions(offersMenu: false).menuItems(link).count, 0, "A block with its own menu offers them there.")
        let web = try ObsidianMarkdownParser(baseURL: URL(fileURLWithPath: "/Vault"), textSize: 17)
            .attributedString(for: "| Chart |\n| --- |\n| ![chart](https://example.com/chart.png) |\n")
        XCTAssertEqual(web.runs.compactMap(\.link), [], "A web image in a table has no zoom link, so no menu and no tab.")
    }

    /// A rendered block's menu opened on a picture starts with its commands, before the block's own.
    func testABlocksMenuOnAPictureStartsWithThePicturesCommands() throws {
        let pictures = RenderedBlockPictures()
        pictures.frames = [ZoomablePictureFrame(path: try VaultPath("A.png"), frame: CGRect(x: 10, y: 10, width: 100, height: 80)),
                           ZoomablePictureFrame(path: try VaultPath("B.png"), frame: CGRect(x: 60, y: 40, width: 100, height: 80))]
        XCTAssertEqual(pictures.picture(at: CGPoint(x: 20, y: 20))?.path, try VaultPath("A.png"))
        XCTAssertEqual(pictures.picture(at: CGPoint(x: 80, y: 60))?.path, try VaultPath("B.png"), "Where two overlap, the one drawn last is on top.")
        XCTAssertNil(pictures.picture(at: CGPoint(x: 300, y: 300)))

        let context = RenderedBlockMenuContext()
        let tabbed = actions()
        context.itemsAtPoint = { _ in [RenderedBlockMenuItem(title: "Row")] }
        context.pictureItemsAtPoint = { point in pictures.picture(at: point).map { picture in tabbed.blockMenuItems(for: picture) } ?? [] }
        XCTAssertEqual(context.items(at: CGPoint(x: 20, y: 20)).map(\.title), ["Zoom In", "Open in New Tab", "Open to the Right", "Row"])
        XCTAssertEqual(context.items(at: CGPoint(x: 300, y: 300)).map(\.title), ["Row"])
        context.items(at: CGPoint(x: 20, y: 20))[1].action?()
        XCTAssertEqual(openedPictures.map(\.0), [try VaultPath("A.png")])
    }

    #if os(macOS)
    @Observable
    @MainActor
    final class RowLoading {
        var loadedPhotoCount = 0
    }

    /// Photos one under another that stand on the block's bottom, so each that loads moves those above it.
    private struct LoadingPhotos: View {
        let image: CGImage
        let paths: [VaultPath]
        let loading: RowLoading

        var body: some View {
            VStack(spacing: 0) {
                ForEach(paths.prefix(loading.loadedPhotoCount), id: \.self) { path in
                    InlinePictureView(image: image, description: "Photo", path: path, isDrawing: false).frame(width: 40, height: 40)
                }
            }
            .frame(width: 200, height: 400, alignment: .bottomLeading)
        }
    }

    /// HUNT-2025: SwiftUI drops preference actions when a view changes several times in one frame, as a row does whose photos
    /// load together: the block's menu knew five or six of seven, at places they had left.
    func testABlocksMenuKnowsEveryPhotoOfARowThatLoadsInOneFrame() throws {
        let menuContext = RenderedBlockMenuContext()
        let loading = RowLoading()
        let paths = try (1...7).map { number in try VaultPath("Photo \(number).png") }
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let block = LoadingPhotos(image: try XCTUnwrap(bitmap.makeImage()), paths: paths, loading: loading)
            .modifier(RenderedBlockPictureMenu())
            .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName))
            .environment(\.renderedBlockMenuContext, menuContext)
        let hosting = NSHostingView(rootView: block)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        defer { window.close() }
        hosting.layoutSubtreeIfNeeded()

        // An animation of its own makes each photo's arrival a separate update, all of them in one frame.
        for count in 1...paths.count {
            withAnimation(.linear(duration: 0.01 * Double(count))) { loading.loadedPhotoCount = count }
        }
        hosting.layoutSubtreeIfNeeded()
        let drawnPictures = try XCTUnwrap(menuContext.drawnPictures)
        XCTAssertEqual(drawnPictures.frames.map(\.path), paths)
        XCTAssertEqual(drawnPictures.frames.map(\.frame.minY), (0..<7).map { index in 120 + CGFloat(index) * 40 })
        XCTAssertEqual(drawnPictures.picture(at: CGPoint(x: 20, y: 140))?.path, paths[0], "A press on the first photo finds it.")
    }
    #endif

    // MARK: Buttons while the pointer rests on a picture

    func testThePicturesButtonsShowAtOnceAndStayWhileThePointerMovesOntoThem() async throws {
        let clock = ManualClock()
        let hover = ReadingPictureHover(clock: clock)
        let frame = CGRect(x: 40, y: 300, width: 200, height: 120)
        hover.pointerEntered(try zoomLink("Scan.png"), frame: frame)
        XCTAssertEqual(hover.hoveredPicture, ReadingPictureHover.HoveredPicture(path: try VaultPath("Scan.png"), windowFrame: frame))

        // The buttons are drawn over the picture, so reaching them leaves the picture's link first.
        hover.pointerLeftLink()
        try await clock.awaitPendingSleepers()
        hover.pointerEnteredButtons()
        clock.advance(by: ReadingPictureHover.hideDelay)
        await ManualClock.letResumedTasksRun()
        XCTAssertNotNil(hover.hoveredPicture, "On the buttons, they stay.")

        hover.pointerLeftButtons()
        try await clock.awaitPendingSleepers()
        clock.advance(by: ReadingPictureHover.hideDelay - .milliseconds(1))
        await ManualClock.letResumedTasksRun()
        XCTAssertNotNil(hover.hoveredPicture, "Not before the delay.")
        clock.advance(by: .milliseconds(1))
        try await waitUntil("the buttons go once the pointer left both") { hover.hoveredPicture == nil }
    }

    func testAnotherLinkOrAScrollHidesThePicturesButtonsAtOnce() throws {
        let hover = ReadingPictureHover(clock: ManualClock())
        let frame = CGRect(x: 0, y: 0, width: 50, height: 50)
        hover.pointerEntered(try zoomLink("Scan.png"), frame: frame)
        hover.pointerEntered(try XCTUnwrap(URL(string: GraphiteOpenLink.markdownDestination(target: "Lecture"))), frame: frame)
        XCTAssertNil(hover.hoveredPicture, "A note link shows no picture buttons.")
        hover.pointerEntered(try zoomLink("Scan.png"), frame: frame)
        hover.hide()
        XCTAssertNil(hover.hoveredPicture)
    }

    /// The reading view's texts follow the pointer only when pictures or preview cards ask.
    func testTheReadingViewsTextsFollowThePointerOnlyForPicturesOrPreviews() throws {
        let note = try VaultPath("Note.md")
        XCTAssertNil(ReadingPictureHover.linkHoverAction(pictures: nil, previews: nil, sourceNote: note))
        XCTAssertNotNil(ReadingPictureHover.linkHoverAction(pictures: ReadingPictureHover(clock: ManualClock()), previews: nil, sourceNote: note))
    }
}
