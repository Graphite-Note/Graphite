/**
 * File: LivePreviewTableGripHoldHostedTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: On the iPad, a finger that rests on a table's grip before moving still drags its column or row, inside a view
 *              with a long-press menu as a Live Preview block has: the menu began to lift and took the touch, so the drag did
 *              nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LivePreviewTableGripHoldHostedTests: XCTestCase {
    private var window: UIWindow?
    private var source = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n"
    private let editor = LivePreviewTableEditor()
    private let menu = BlockMenu()
    /// The table's cells: three columns of 100 points and three rows of 40.
    private let layout = TableCellGrid(rowBounds: (0..<3).map { row in CGRect(x: 0, y: row * 40, width: 300, height: 40) },
                                       columnBounds: (0..<3).map { column in CGRect(x: column * 100, y: 0, width: 100, height: 120) },
                                       bounds: CGRect(x: 0, y: 0, width: 300, height: 120))
    /// Where the table is in its block, which has room around it for the grips.
    private static let tableOrigin = CGPoint(x: 40, y: 40)

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    private func viewUpdates() {
        editor.update(source: source, textSize: 16, sourceEditing: RenderedBlockSourceEditing(replaceSource: { [unowned self] _, transform in
            self.source = transform(self.source) ?? self.source
            self.viewUpdates()
        }, setIsEditingInView: { _, _ in }))
    }

    func testAColumnGripHeldBeforeItMovesStillMovesTheColumn() async throws {
        try showGrips(editing: TableCellPosition(row: 1, column: 0))
        let start = try gripCenter(ofColumn: true)
        try await dragAfterHolding(from: start, to: CGPoint(x: start.x + 200, y: start.y))
        XCTAssertGreaterThan(menu.configurationRequests, 0, "The block's long-press menu began to lift under the held finger.")
        try await waitUntil("the column moves", timeoutSeconds: 3) { self.source.hasPrefix("| B | C | A |") }
        XCTAssertEqual(source, "| B | C | A |\n| --- | --- | --- |\n| 2 | 3 | 1 |\n| 5 | 6 | 4 |\n", "The held then dragged grip moved its column.")
    }

    func testARowGripHeldBeforeItMovesStillMovesTheRow() async throws {
        try showGrips(editing: TableCellPosition(row: 2, column: 1))
        let start = try gripCenter(ofColumn: false)
        try await dragAfterHolding(from: start, to: CGPoint(x: start.x, y: start.y - 40))
        try await waitUntil("the row moves", timeoutSeconds: 3) { self.source.contains("| 4 | 5 | 6 |\n| 1 |") }
        XCTAssertEqual(source, "| A | B | C |\n| --- | --- | --- |\n| 4 | 5 | 6 |\n| 1 | 2 | 3 |\n", "The held then dragged grip moved its row.")
    }

    func testAColumnGripDraggedAtOnceMovesTheColumn() async throws {
        try showGrips(editing: TableCellPosition(row: 1, column: 0))
        let start = try gripCenter(ofColumn: true)
        try await dragAfterHolding(from: start, to: CGPoint(x: start.x + 200, y: start.y), holdSeconds: 0)
        try await waitUntil("the column moves", timeoutSeconds: 3) { self.source.hasPrefix("| B | C | A |") }
    }

    /// A finger down, still for half a second, as a person settles on a grip, then moved and lifted.
    private func dragAfterHolding(from start: CGPoint, to end: CGPoint, holdSeconds: Double = 0.5) async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let window = try XCTUnwrap(window)
        XCTAssertTrue(window.hitTest(start, with: nil) is TableGripTouchView,
                      "The finger lands on the grip, not on \(String(describing: window.hitTest(start, with: nil)))")
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [start])
        await touches.hold(seconds: holdSeconds)
        await touches.slide(to: [end], steps: 20)
        await touches.hold(seconds: 0.2)
        touches.end()
    }

    /// The grips of the edited cell's row and column, in a view with a long-press menu as a Live Preview block's view has.
    @discardableResult private func showGrips(editing cell: TableCellPosition) throws -> UIView {
        viewUpdates()
        editor.layout = layout
        editor.tablePlacement = TablePlacementInBlock(origin: Self.tableOrigin, blockSize: CGSize(width: 380, height: 200))
        editor.beginEditing(cell)
        let host = UIHostingController(rootView: AnyView(ZStack(alignment: .topLeading) {
            LivePreviewTableGrips(layout: layout, editor: editor, hoveredCell: nil)
        }
        .frame(width: 300, height: 120, alignment: .topLeading)
        .offset(x: Self.tableOrigin.x, y: Self.tableOrigin.y)
        .frame(width: 380, height: 200, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let block = UIViewController()
        block.view.addInteraction(UIContextMenuInteraction(delegate: menu))
        block.addChild(host)
        host.view.frame = block.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        block.view.addSubview(host.view)
        host.didMove(toParent: block)
        window.rootViewController = block
        window.makeKeyAndVisible()
        self.window = window
        host.view.layoutIfNeeded()
        return host.view
    }

    /// The middle of the edited cell's column grip, which is wider than tall, or of its row grip, in the window.
    private func gripCenter(ofColumn column: Bool) throws -> CGPoint {
        let window = try XCTUnwrap(window)
        var grips: [UIView] = []
        var pending: [UIView] = [window]
        while let view = pending.popLast() {
            if view is TableGripTouchView { grips.append(view) }
            pending.append(contentsOf: view.subviews)
        }
        let grip = try XCTUnwrap(grips.first { ($0.bounds.width > $0.bounds.height) == column }, "The grip shows: \(grips)")
        return grip.convert(CGPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: window)
    }
}

/// A block's long-press menu: it has a menu wherever it is pressed, as a table block has its cell and grip menus.
@MainActor
private final class BlockMenu: NSObject, UIContextMenuInteractionDelegate {
    var configurationRequests = 0

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        configurationRequests += 1
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [UIAction(title: "Move column left") { _ in }])
        }
    }
}
#endif
