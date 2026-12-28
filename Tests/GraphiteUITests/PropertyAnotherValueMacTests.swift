/**
 * File: PropertyAnotherValueMacTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A second value for a property that holds one, as the Mac adds it: Add Another Value and Add Another Link
 *              from the menu a right-click on the property opens, and the item typed into the field they show.
 *              Pictures are written when `GRAPHITE_PAGE_LOOK_PICTURES` names a folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PropertyAnotherValueMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    /// A note's properties, written by its panel.
    @Observable
    final class Note {
        var properties: [NoteProperty]

        init(properties: [NoteProperty]) { self.properties = properties }
    }

    private struct NotePanel: View {
        let note: Note

        var body: some View {
            PropertiesPanel(properties: note.properties) { written in note.properties = written }
                .padding(16)
                .frame(width: 560, height: 260, alignment: .topLeading)
                .background(Color(nsColor: .textBackgroundColor))
        }
    }

    override func setUp() async throws {
        // A menu item runs its action through the application.
        _ = NSApplication.shared
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    private func showPanel(of note: Note) -> NSHostingView<NotePanel> {
        let hosting = NSHostingView(rootView: NotePanel(note: note))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { child in [child] + descendants(of: child) }
    }

    private func editableFields(in view: NSView) -> [NSTextField] {
        descendants(of: view).compactMap { descendant in descendant as? NSTextField }.filter(\.isEditable)
    }

    /// The menu a right-click opens at a point measured from the view's top left corner.
    private func menu(at point: CGPoint, in view: NSView) throws -> NSMenu? {
        let window = try XCTUnwrap(view.window)
        let location = CGPoint(x: point.x, y: view.bounds.height - point.y)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: location, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = view.menu(for: click)
        menu?.update()
        return menu
    }

    /// Chooses a command from the menu of the panel's one property, looked for down the panel as its heading's height is
    /// the panel's own matter.
    private func choose(_ title: String, in view: NSView) throws {
        for height in stride(from: CGFloat(10), to: 200, by: 6) {
            guard let menu = try menu(at: CGPoint(x: 60, y: height), in: view),
                  let index = menu.items.firstIndex(where: { item in item.title == title }) else { continue }
            menu.performActionForItem(at: index)
            return
        }
        XCTFail("No right-click on the property offers “\(title)”.")
    }

    /// Types over whatever the next item's field starts with, and leaves the field, which keeps the item.
    private func type(_ item: String, startingWith startingText: String, in view: NSView) async throws {
        let window = try XCTUnwrap(view.window)
        try await waitUntil("the next item's field has the keyboard") { (window.firstResponder as? NSTextView)?.string == startingText }
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText(item, replacementRange: NSRange(location: 0, length: (startingText as NSString).length))
        XCTAssertTrue(window.makeFirstResponder(nil))
    }

    private func savePicture(of view: NSView, named name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["GRAPHITE_PAGE_LOOK_PICTURES"] else { return }
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent("mac-\(name).png"))
    }

    func testAddAnotherValueInTheRightClickMenuMakesATextAList() async throws {
        let note = Note(properties: [NoteProperty(key: "city", value: .text("Paris"))])
        let hosting = showPanel(of: note)
        try await waitUntil("the value's field shows") { !self.editableFields(in: hosting).isEmpty }
        try choose("Add Another Value", in: hosting)
        XCTAssertEqual(note.properties.first?.value, .text("Paris"), "Nothing is written before a second value is.")
        try await type("Lyon", startingWith: "", in: hosting)
        try await waitUntil("both values are written") { note.properties.first?.value == .list(["Paris", "Lyon"]) }
        try savePicture(of: hosting, named: "another-value")
    }

    func testAddAnotherLinkStartsTheFieldAsALink() async throws {
        let note = Note(properties: [NoteProperty(key: "trip", value: .text("[[Paris]]"))])
        let hosting = showPanel(of: note)
        try choose("Add Another Link", in: hosting)
        try await type("[[Lyon]]", startingWith: "[[", in: hosting)
        try await waitUntil("both links are written") { note.properties.first?.value == .list(["[[Paris]]", "[[Lyon]]"]) }
        try savePicture(of: hosting, named: "another-link")
    }

    /// Two plain numbers in one text read as a place, but outside a place property they can as well be a score.
    func testAPairOfPlainNumbersTakesAnotherValueNotAnotherPlace() async throws {
        let note = Note(properties: [NoteProperty(key: "score", value: .text("3, 4"))])
        let hosting = showPanel(of: note)
        try choose("Add Another Value", in: hosting)
        try await type("5, 6", startingWith: "", in: hosting)
        try await waitUntil("both scores are written") { note.properties.first?.value == .list(["3, 4", "5, 6"]) }
        try savePicture(of: hosting, named: "another-score")
    }

    /// A field left empty leaves the note as it was.
    func testLeavingTheFieldEmptyKeepsTheOneValue() async throws {
        let note = Note(properties: [NoteProperty(key: "city", value: .text("Paris"))])
        let hosting = showPanel(of: note)
        try await waitUntil("the value's field shows") { !self.editableFields(in: hosting).isEmpty }
        try choose("Add Another Value", in: hosting)
        try await type("", startingWith: "", in: hosting)
        try await waitUntil("the value's own field is back") { self.editableFields(in: hosting).contains { field in field.stringValue == "Paris" } }
        XCTAssertEqual(note.properties.first?.value, .text("Paris"))
    }
}
#endif
