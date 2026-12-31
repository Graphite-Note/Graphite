/**
 * File: ToolbarSymbolLabelTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The window's toolbar buttons with their symbols made as images look like those with named symbols, keep the
 *              menus' symbol size in the overflow menu, and cost the main thread less.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ToolbarSymbolLabelTests: XCTestCase {
    private static let symbolNames = ["square.and.pencil", "chevron.backward", "chevron.forward", "textformat", "paperclip", "ellipsis",
                                      "sidebar.right", "pencil.tip.crop.circle", "square.grid.2x2", "doc.text.magnifyingglass"]

    private struct Bar: View {
        let showsButtons: Bool
        let usesNames: Bool

        var body: some View {
            Text("Page").frame(width: 900, height: 300).toolbar {
                if showsButtons {
                    ToolbarItemGroup(placement: .primaryAction) {
                        ForEach(ToolbarSymbolLabelTests.symbolNames, id: \.self) { name in
                            if usesNames { Button(name, systemImage: name) {} } else { Button(name, toolbarSymbol: name) {} }
                        }
                    }
                }
            }
        }
    }

    /// A window whose bar just got its buttons, and the instructions they took in millions.
    private func windowWithButtons(usesNames: Bool) -> (window: NSWindow, instructions: Double) {
        let controller = NSHostingController(rootView: Bar(showsButtons: false, usesNames: usesNames))
        controller.sceneBridgingOptions = [.toolbars]
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable]
        window.isReleasedWhenClosed = false
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.close() }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let before = ProcessorInstructions.ofThisProcess()
        controller.rootView = Bar(showsButtons: true, usesNames: usesNames)
        window.layoutIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(window.toolbar?.items.count, Self.symbolNames.count, "Every button is in the window's toolbar.")
        return (window, ProcessorInstructions.ofThisProcess() - before)
    }

    func testTheButtonsAreAsLargeAsWithNamedSymbols() throws {
        let named = try XCTUnwrap(windowWithButtons(usesNames: true).window.toolbar?.items)
        let made = try XCTUnwrap(windowWithButtons(usesNames: false).window.toolbar?.items)
        for (namedItem, madeItem) in zip(named, made) {
            let namedWidth = try XCTUnwrap(namedItem.view).frame.width, madeWidth = try XCTUnwrap(madeItem.view).frame.width
            XCTAssertEqual(madeWidth, namedWidth, accuracy: 1, "\(namedItem.label) in the bar")
            XCTAssertEqual(madeItem.label, namedItem.label, "The title the bar and VoiceOver name the button by")
        }
    }

    func testTheSymbolsInkIsWhereANamedSymbolsIs() throws {
        for name in Self.symbolNames {
            let named = try ink(of: Image(systemName: name).font(.system(size: 13, weight: .medium)).imageScale(.large))
            let made = try ink(of: ToolbarSymbolImage(systemImage: name))
            XCTAssertEqual(made.width, named.width, accuracy: 1, "\(name)'s width")
            XCTAssertEqual(made.height, named.height, accuracy: 1, "\(name)'s height")
            XCTAssertEqual(made.midX, named.midX, accuracy: 1, "\(name) from side to side")
            XCTAssertEqual(made.midY, named.midY, accuracy: 1, "\(name) up and down")
        }
    }

    /// AppKit's overflow menu (») takes the images of the buttons that find no room in the bar.
    func testTheOverflowMenusSymbolsKeepTheMenusSize() throws {
        let named = try XCTUnwrap(windowWithButtons(usesNames: true).window.toolbar?.items)
        let made = try XCTUnwrap(windowWithButtons(usesNames: false).window.toolbar?.items)
        for (namedItem, madeItem) in zip(named, made) {
            XCTAssertEqual(madeItem.menuFormRepresentation?.title, namedItem.menuFormRepresentation?.title)
            XCTAssertEqual(try XCTUnwrap(madeItem.menuFormRepresentation?.image).size, try XCTUnwrap(namedItem.menuFormRepresentation?.image).size,
                           "\(namedItem.label) in the overflow menu")
        }
    }

    /// 1,055 against 697 million instructions for ten buttons in a window of their own (2026-12-31).
    func testTheButtonsTakeLessWorkThanWithNamedSymbols() {
        // The first bar of a process also loads what every later one uses.
        _ = windowWithButtons(usesNames: true)
        let named = windowWithButtons(usesNames: true).instructions
        let made = windowWithButtons(usesNames: false).instructions
        print("Toolbar of ten buttons: \(Int(made)) M instructions with images, \(Int(named)) M with names")
        XCTAssertGreaterThan(made, 0, "The system counts instructions")
        XCTAssertLessThan(made, named * 0.9)
    }

    func testAnUnknownSymbolStillDrawsItsTitle() {
        let host = NSHostingView(rootView: ToolbarSymbolLabel(title: "Entry", systemImage: "no.such.symbol.anywhere").fixedSize())
        XCTAssertGreaterThan(host.fittingSize.width, 20)
    }

    /// The box of the dark pixels of `symbol`, drawn black in the middle of a white square of 40 points, in points.
    private func ink(of symbol: some View) throws -> CGRect {
        let scale = 4
        let renderer = ImageRenderer(content: symbol.foregroundStyle(Color.black).frame(width: 40, height: 40).background(Color.white))
        renderer.scale = CGFloat(scale)
        let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        var box = CGRect.null
        for row in 0..<picture.pixelsHigh {
            for column in 0..<picture.pixelsWide where (picture.colorAt(x: column, y: row)?.brightnessComponent ?? 1) < 0.5 {
                box = box.union(CGRect(x: column, y: row, width: 1, height: 1))
            }
        }
        XCTAssertFalse(box.isNull, "The symbol draws")
        return CGRect(x: box.minX / CGFloat(scale), y: box.minY / CGFloat(scale), width: box.width / CGFloat(scale), height: box.height / CGFloat(scale))
    }
}
#endif
