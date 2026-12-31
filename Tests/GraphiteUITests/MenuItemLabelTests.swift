/**
 * File: MenuItemLabelTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Toolbar menus whose entries carry made symbol images take less work than the same
 *              menus with named symbols, and an unknown symbol still draws.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// The Library → List switch spent about 1 s laying out the window's toolbar again, half of
/// it SwiftUI looking up the named symbols of the toolbar menus' entries at each of about 20 reads
/// of the toolbar items (sampled 2026-11-10). `MenuItemLabel` hands the Mac made images instead.
@MainActor
final class MenuItemLabelTests: XCTestCase {
    @Observable final class ToolbarSwitch { var showsItems = false }

    private static let symbolNames = ["bold", "italic", "strikethrough", "highlighter", "function", "eye.slash", "list.bullet",
                                      "list.number", "checklist", "text.quote", "tablecells", "text.bubble", "curlybraces", "minus",
                                      "number", "link", "photo.on.rectangle", "camera", "doc.viewfinder", "doc.badge.plus"]

    /// Four toolbar menus of 18 entries each, about as many as a note's Format, Insert and More menus hold.
    private struct ToolbarWithMenus: View {
        let toolbarSwitch: ToolbarSwitch
        let usesMadeImages: Bool

        var body: some View {
            Text("Page").frame(width: 900, height: 500)
                .toolbar {
                    if toolbarSwitch.showsItems {
                        ToolbarItemGroup(placement: .primaryAction) {
                            ForEach(0..<4, id: \.self) { menuIndex in
                                Menu("Menu \(menuIndex)", systemImage: "textformat") {
                                    ForEach(0..<18, id: \.self) { entryIndex in
                                        let symbolName = MenuItemLabelTests.symbolNames[(entryIndex + menuIndex) % MenuItemLabelTests.symbolNames.count]
                                        if usesMadeImages {
                                            Button("Entry \(entryIndex)", menuSymbol: symbolName) {}
                                        } else {
                                            Button("Entry \(entryIndex)", systemImage: symbolName) {}
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
        }
    }

    /// The fewest instructions, in millions, of the five times the toolbar's items appear and are laid out.
    private func fewestInstructionsForItemsToAppear(usesMadeImages: Bool) -> Double {
        let toolbarSwitch = ToolbarSwitch()
        let controller = NSHostingController(rootView: ToolbarWithMenus(toolbarSwitch: toolbarSwitch, usesMadeImages: usesMadeImages))
        controller.sceneBridgingOptions = [.toolbars]
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable]
        window.isReleasedWhenClosed = false
        window.showInvisibly()
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        var fewest = Double.infinity
        for _ in 0..<5 {
            let start = ProcessorInstructions.ofThisProcess()
            toolbarSwitch.showsItems = true
            for _ in 0..<5 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            window.layoutIfNeeded()
            window.displayIfNeeded()
            fewest = min(fewest, ProcessorInstructions.ofThisProcess() - start)
            XCTAssertEqual(window.toolbar?.items.count, 4, "The four menus are in the window's toolbar.")
            toolbarSwitch.showsItems = false
            for _ in 0..<5 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            window.layoutIfNeeded()
        }
        return fewest
    }

    func testToolbarMenusWithMadeSymbolImagesTakeLessWorkThanWithNamedSymbols() {
        let namedSymbols = fewestInstructionsForItemsToAppear(usesMadeImages: false)
        let madeImages = fewestInstructionsForItemsToAppear(usesMadeImages: true)
        // In time, measured 2026-11-10 on the development Mac: about 255 ms named, 155 ms made, 100 ms for plain buttons (50 ms
        // of it the waits above). Compared in instructions since 2026-12-31: at a load average of 470 the times said the opposite.
        print("Toolbar menus: \(Int(madeImages)) M instructions with images, \(Int(namedSymbols)) M with names")
        XCTAssertLessThan(madeImages, namedSymbols * 0.85)
    }

    func testAnUnknownSymbolStillDrawsItsTitle() throws {
        let host = NSHostingView(rootView: MenuItemLabel(title: "Entry", systemImage: "no.such.symbol.anywhere").fixedSize())
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 20, "The title is drawn when the symbol does not exist.")
    }
}
#endif
