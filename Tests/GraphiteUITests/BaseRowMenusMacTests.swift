/**
 * File: BaseRowMenusMacTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The right-click menu of a base's table on the Mac: over a value, in an empty cell, beside the last column
 *              and on a column's header, in the base's own tab and in a note in Live Preview, whose block has a menu too.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BaseRowMenusMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    private func show(_ hostingView: NSView) -> NSView {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.showInvisibly()
        windows.append(window)
        return hostingView
    }

    /// The titles of the menu a right-click opens at a point measured from the view's top left corner.
    private func menuTitles(at point: CGPoint, in view: NSView) throws -> [String] {
        let window = try XCTUnwrap(view.window)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: point.x, y: view.bounds.height - point.y), modifierFlags: [],
                                                     timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = view.menu(for: click)
        menu?.update()
        return menu?.items.map(\.title) ?? []
    }

    /// Two notes, of which only the first has a status, in a table with two columns.
    private func table() throws -> some View {
        let definition = try BaseDefinition.parse("views:\n  - type: table\n    name: Table\n    order: [file.name, note.status]\n")
        let records = try [("Alpha.md", "status: open"), ("Beta.md", "pages: 3")].map { name, property in
            BaseFileRecord(path: try VaultPath(name), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: property)))
        }
        let result = BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
        let actions = BaseViewActions(openPath: { _ in }, openLink: { _ in }, editRequest: { path, property, _ in
            property == .file("name") ? nil : BaseEditRequest(path: path, property: property, displayName: "status", kind: .text, currentValue: nil)
        }, beginEditing: { _ in }, toggleCheckbox: { _, _ in }, requestedCheckboxValue: { _ in nil }, thumbnails: BaseThumbnailStore(),
                                      vaultRoot: URL(filePath: "/Row menus vault"), contentVersion: 0) // No picture is read.
        return BaseTableView(result: result, sortKeys: [], actions: actions, sort: { _, _ in }).frame(width: 900, height: 200)
    }

    /// Where the table's parts are: its header and rows are as high as a row of the Mac's bases, its columns 240 and 170 wide.
    private enum Place {
        static let header = CGPoint(x: 300, y: 15), fileName = CGPoint(x: 200, y: 45), value = CGPoint(x: 300, y: 45), emptyCell = CGPoint(x: 300, y: 75)
        static let besideTheColumns = CGPoint(x: 800, y: 75)
    }

    func testARightClickAnywhereOnARowOpensTheMenuOfTheCellThere() async throws {
        let view = show(NSHostingView(rootView: try table().frame(maxHeight: .infinity, alignment: .top)))
        try await waitUntil("the rows are laid out") { try self.menuTitles(at: Place.value, in: view) == ["Open", "Edit “status”…"] }
        XCTAssertEqual(try menuTitles(at: Place.emptyCell, in: view), ["Open", "Edit “status”…"], "A cell without a value yet")
        XCTAssertEqual(try menuTitles(at: Place.fileName, in: view), ["Open"], "A name is not edited in its cell")
        XCTAssertEqual(try menuTitles(at: Place.besideTheColumns, in: view), ["Open"], "A click there opens the note too")
    }

    /// The block's own menu, Edit Source, had taken the place of the rows' menus.
    func testABaseInLivePreviewKeepsItsMenusAndTheBlockKeepsItsOwnBesideThem() async throws {
        let table = try table()
        let block = VStack(spacing: 0) {
            Color.clear.frame(height: 50)
            table.modifier(BaseMenusInNoteBlock())
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName))
        let view = show(RenderedBlockHost.makeRenderedBlockHost(root: RenderedBlockRoot(view: AnyView(block), revealSource: {})))
        func below(_ place: CGPoint) -> CGPoint { CGPoint(x: place.x, y: place.y + 50) }
        try await waitUntil("the rows are laid out") { try self.menuTitles(at: below(Place.value), in: view) == ["Open", "Edit “status”…"] }
        XCTAssertEqual(try menuTitles(at: below(Place.header), in: view), ["Sort Ascending", "Sort Descending"])
        XCTAssertEqual(try menuTitles(at: CGPoint(x: 300, y: 25), in: view), ["Edit Source"], "Above the base")
        XCTAssertEqual(try menuTitles(at: below(CGPoint(x: 300, y: 180)), in: view), ["Edit Source"], "Below its rows")
    }
}
#endif
