/**
 * File: CanvasPaintOrderTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Cards and connections drawn without their content, far out on a canvas, keep the order of the file: cards
 *              of two colors that overlap do not trade places from one drawing to the next.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

final class CanvasPaintOrderTests: XCTestCase {
    func testCardsThatFollowEachOtherInOneColorArePaintedTogetherInTheFilesOrder() {
        let colors: [CanvasColor?] = [nil, nil, .preset(1), nil, .preset(1), .preset(1)]
        XCTAssertEqual(CanvasPaintOrder.batches(ofColors: colors), [
            CanvasPaintOrder.Batch(color: nil, positions: [0, 1]), CanvasPaintOrder.Batch(color: .preset(1), positions: [2]),
            CanvasPaintOrder.Batch(color: nil, positions: [3]), CanvasPaintOrder.Batch(color: .preset(1), positions: [4, 5])
        ])
        XCTAssertEqual(CanvasPaintOrder.batches(ofColors: []), [])
    }

    func testABoardWithManyRunsIsPaintedByColorTheFirstColorFirst() {
        let count = CanvasPaintOrder.maximumRunCount + 1
        let colors = (0..<count).map { position in CanvasColor?.some(.preset(6 - position % 6)) }
        let batches = CanvasPaintOrder.batches(ofColors: colors)
        XCTAssertEqual(batches.map(\.color), [6, 5, 4, 3, 2, 1].map(CanvasColor.preset))
        XCTAssertEqual(batches.flatMap(\.positions).sorted(), Array(0..<count))
        XCTAssertEqual(batches.first?.positions.prefix(3), [0, 6, 12])
    }

    func testLinesOfOneColorAreOnePathTheFirstColorFirst() {
        var paths = CanvasPathsByColor()
        let colors: [CanvasColor?] = [.preset(5), nil, .preset(1), .preset(3), nil, .preset(5), .preset(2)]
        for (position, color) in colors.enumerated() {
            paths.add(color) { path in path.addRect(CGRect(x: position * 10, y: 0, width: 5, height: 5)) }
        }
        XCTAssertEqual(paths.inOrder.map(\.color), [.preset(5), nil, .preset(1), .preset(3), .preset(2)])
        XCTAssertEqual(paths.inOrder.map(\.path.boundingRect.maxX), [55, 45, 25, 35, 65])
    }
}

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteIndex

@MainActor
final class CanvasDistantCardsMacTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.close()
        window = nil
    }

    /// A board of `json`, zoomed out until its cards are plain shapes, shown in a window nobody sees.
    private func showBoard(_ json: String) async throws -> NSView {
        let vault = try TemporaryVault.make(prefix: "CanvasDistantCards", for: self)
        let canvasPath = try VaultPath("Board.canvas")
        try vault.writeFile(canvasPath.rawValue, text: json)
        let store = VaultStore(root: vault.root)
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: try IsolatedDeviceState.make(prefix: "CanvasDistantCards", for: self).preferences) { _ in }
        let environment = CanvasCardEnvironment(
            canvasPath: canvasPath, root: vault.root, index: try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite")),
            configuration: ReadingConfiguration(), renderCache: CanvasCardRenderCache(), follow: { _, _, _ in }, open: { _ in }, openPDF: { _, _ in },
            baseContext: nil, imageActions: nil)
        let hosting = NSHostingView(rootView: CanvasBoardView(session: session, environment: environment).frame(width: 400, height: 300))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.showInvisibly()
        self.window = window
        hosting.layoutSubtreeIfNeeded()
        // The board opens fitted to its view; from here the cards are plain shapes, 50 points a side.
        try await waitUntil("the board has its size") { session.viewSize.width == 400 }
        session.setViewport(CanvasViewport(scale: 0.1, origin: CGPoint(x: -1_000, y: -1_000)), animated: false)
        return hosting
    }

    private func color(at point: CGPoint, in view: NSView) throws -> NSColor {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        return try XCTUnwrap(bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.deviceRGB))
    }

    /// Six cards, each of a color of its own and 50 board points further right, so each covers most of the one before.
    func testTheLastCardOfTheFileIsOverTheOthersFarOut() async throws {
        let colors = ["#ff0000", "#ffff00", "#00ff00", "#00ffff", "#ff00ff", "#0000ff"]
        let cards = colors.enumerated().map { position, color in
            "{\"id\":\"\(position)\",\"type\":\"text\",\"text\":\"\",\"x\":\(position * 50),\"y\":0,\"width\":500,\"height\":500,\"color\":\"\(color)\"}"
        }
        let view = try await showBoard("{\"nodes\":[\(cards.joined(separator: ","))],\"edges\":[]}")
        // The last card's middle: its tint is blue, so blue is more than both red and green; no other card's is.
        let middle = CGPoint(x: 100 + 25 + 25, y: 125)
        let besideTheCards = CGPoint(x: 200, y: 125)
        try await waitUntil("the board is drawn far out") {
            let besides = try self.color(at: besideTheCards, in: view)
            return try besides.saturationComponent < 0.02 && self.color(at: middle, in: view).saturationComponent > 0.05
        }
        let drawn = try color(at: middle, in: view)
        XCTAssertGreaterThan(drawn.blueComponent, max(drawn.redComponent, drawn.greenComponent) + 0.04, "The blue card, the last of the file, is on top.")
    }
}
#endif
