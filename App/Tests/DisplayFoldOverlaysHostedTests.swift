/**
 * File: DisplayFoldOverlaysHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The notice banner and the Read Aloud floating player beside a book fold of iPhone Duo's inner display,
 *              drawn with a made-up fold in place of the system's, with nothing spoken.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The notice banner and the Read Aloud floating player drawn over a document of the size of
/// iPhone Duo's inner display held like a book (951 by 669 points), with a made-up fold down
/// its middle standing in for the system's division (`standInDisplayFoldDivisions`), as the
/// root view places them (`placedBesideDisplayFold`). The fold's band must stay clear of both;
/// flat, the player sits at the bottom centre, across where the fold would be. Read Aloud is
/// prepared without playing: nothing is spoken.
@MainActor
final class DisplayFoldOverlaysHostedTests: XCTestCase {
    private var window: UIWindow?
    private var workspace: WorkspaceModel?

    /// The inner display held like a book, and its fold, as in `DisplayFoldLayoutTests`.
    private static let innerDisplaySize = CGSize(width: 951, height: 669)
    private static let bookFold = CGRect(x: 455, y: 0, width: 40, height: 669)
    private static let documentColor = UIColor(red: 0.25, green: 0.5, blue: 0.75, alpha: 1)

    override func tearDown() async throws {
        workspace?.activeReadAloud.clear()
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        workspace = nil
    }

    func testNoticeBannerAndReadAloudPlayerStayBesideABookFold() async throws {
        let workspace = try await readyPlayer()
        let picture = try await draw(workspace, standInFolds: [Self.bookFold], named: "Duo book fold: notice and Read Aloud player")
        let leading = 0..<Int(Self.bookFold.minX), band = Int(Self.bookFold.minX)..<Int(Self.bookFold.maxX)
        let trailing = Int(Self.bookFold.maxX)..<Int(Self.innerDisplaySize.width)
        XCTAssertEqual(picture.coveredPixels(columns: band), 0, "Nothing is drawn on the fold.")
        XCTAssertEqual(picture.coveredPixels(columns: trailing), 0, "The banner and the player share the leading side.")
        XCTAssertGreaterThan(picture.coveredPixels(columns: leading, rows: 0..<120), 500, "The banner is drawn at the top of the leading side.")
        XCTAssertGreaterThan(picture.coveredPixels(columns: leading, rows: picture.height - 220..<picture.height), 2_000,
                             "The player is drawn at the foot of the leading side.")
        let player = try XCTUnwrap(workspace.activeReadAloudNavigator.playerFrameInWindow)
        XCTAssertLessThanOrEqual(player.maxX, Self.bookFold.minX, "Player \(player) ends before the fold.")
        XCTAssertGreaterThan(player.width, 300, "Player \(player) keeps its width beside the fold.")
        XCTAssertNotEqual(workspace.activeReadAloud.session.state, .speaking)
    }

    /// Flat, with no fold, the same overlays cross the middle: the check above sees them.
    func testFlatTheSameOverlaysCrossTheMiddle() async throws {
        let workspace = try await readyPlayer()
        let picture = try await draw(workspace, standInFolds: [], named: "Duo flat: notice and Read Aloud player")
        XCTAssertGreaterThan(picture.coveredPixels(columns: Int(Self.bookFold.minX)..<Int(Self.bookFold.maxX)), 1_000)
        let player = try XCTUnwrap(workspace.activeReadAloudNavigator.playerFrameInWindow)
        XCTAssertLessThan(player.minX, Self.bookFold.minX)
        XCTAssertGreaterThan(player.maxX, Self.bookFold.maxX)
        XCTAssertNotEqual(workspace.activeReadAloud.session.state, .speaking)
    }

    // MARK: - Drawing

    /// A workspace whose Read Aloud has prepared a note without playing it, so its player shows
    /// the note's title and controls as before Play is pressed.
    private func readyPlayer() async throws -> WorkspaceModel {
        let note = "# Fold check\n\nSampling a signal at twice its highest frequency keeps all of its information.\n"
        let directory = try TemporaryVault.make(prefix: "DisplayFoldOverlays", files: ["Fold check.md": note], for: self).root
        let workspace = WorkspaceModel()
        workspace.setCorePluginEnabled(.readAloud, true)
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        try await index.refresh(paths: [try VaultPath("Fold check.md")], root: directory)
        workspace.index = index
        self.workspace = workspace
        workspace.activeReadAloud.readMarkdown(note, path: try VaultPath("Fold check.md"), startsPlaying: false)
        try await waitUntil("the note is prepared") { workspace.activeReadAloud.session.document != nil }
        return workspace
    }

    private func draw(_ workspace: WorkspaceModel, standInFolds: [CGRect], named name: String) async throws -> DrawnPicture {
        let rootView = Color(uiColor: Self.documentColor)
            .ignoresSafeArea()
            .overlay { NoticeBanner(notice: .constant("This storage has no system trash, so “Old draft.md” was moved to the vault's .trash folder instead."))
                .placedBesideDisplayFold(alignment: .top) }
            .overlay { ReadAloudFloatingPlayer(reader: workspace.activeReadAloud, navigator: workspace.activeReadAloudNavigator)
                .placedBesideDisplayFold(alignment: .center) }
            .environment(\.standInDisplayFoldDivisions, standInFolds)
            .environment(\.horizontalSizeClass, .regular)
        let controller = UIHostingController(rootView: rootView)
        controller.safeAreaRegions = []
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.frame = CGRect(origin: .zero, size: Self.innerDisplaySize)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        XCTAssertEqual(window.bounds.size, Self.innerDisplaySize)
        // The player settles at its place: its frame stays the same for half a second.
        var lastFrame: CGRect?
        var unchangedSince = ContinuousClock.now
        try await waitUntil("the player is placed") {
            let frame = workspace.activeReadAloudNavigator.playerFrameInWindow
            if frame != lastFrame { lastFrame = frame; unchangedSince = .now }
            return frame.map { !$0.isEmpty } == true && ContinuousClock.now - unchangedSince > .milliseconds(500)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return try DrawnPicture(image, documentColor: Self.documentColor)
    }
}

/// A picture of the window at one pixel a point, and where something other than the plain
/// document colour is drawn on it.
private struct DrawnPicture {
    let width: Int
    let height: Int
    private let pixels: [UInt8]
    private let documentComponents: [Int]

    init(_ image: UIImage, documentColor: UIColor) throws {
        let cgImage = try XCTUnwrap(image.cgImage)
        width = cgImage.width
        height = cgImage.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = try XCTUnwrap(CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        pixels = buffer
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        documentColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        documentComponents = [red, green, blue].map { component in Int((component * 255).rounded()) }
    }

    /// How many pixels in `columns` and `rows` (from the top) are not the document's colour.
    func coveredPixels(columns: Range<Int>, rows: Range<Int>? = nil) -> Int {
        let rows = rows ?? 0..<height
        var covered = 0
        for row in max(rows.lowerBound, 0)..<min(rows.upperBound, height) {
            for column in max(columns.lowerBound, 0)..<min(columns.upperBound, width) {
                let offset = (row * width + column) * 4
                let differs = (0..<3).contains { channel in abs(Int(pixels[offset + channel]) - documentComponents[channel]) > 12 }
                if differs { covered += 1 }
            }
        }
        return covered
    }
}
#endif
