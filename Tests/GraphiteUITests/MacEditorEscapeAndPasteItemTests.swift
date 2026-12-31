/**
 * File: MacEditorEscapeAndPasteItemTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: Escape in the Mac's note editor goes on to the window, and Edit › Paste answers for a copied picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacEditorEscapeAndPasteItemTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
    }

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    private func makeEditor(text: String) async throws -> MacMarkdownEditorFixture {
        let fixture = try await MacMarkdownEditorFixture(text: text)
        self.fixture = fixture
        fixture.window.makeFirstResponder(fixture.textView)
        return fixture
    }

    private func press(_ characters: String, keyCode: UInt16, _ modifierFlags: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifierFlags, timestamp: 0, windowNumber: window.windowNumber,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
    }

    // MARK: Escape

    /// Stands after the text view where the window does, and notes what reaches it.
    private final class ResponderAfterTheText: NSResponder {
        private(set) var cancelCount = 0
        override func cancelOperation(_ sender: Any?) { cancelCount += 1 }
    }

    /// `NSTextView` has no `cancelOperation(_:)`: calling it raised an exception at each Escape, and the window never heard of the key.
    func testEscapeGoesOnToTheWindow() async throws {
        let editor = try await makeEditor(text: "Some words")
        let after = ResponderAfterTheText()
        after.nextResponder = editor.scrollView.nextResponder
        editor.scrollView.nextResponder = after
        defer { editor.scrollView.nextResponder = after.nextResponder }

        editor.window.sendEvent(try press("\u{1B}", keyCode: 53, in: editor.window))
        XCTAssertEqual(after.cancelCount, 1)
        editor.window.sendEvent(try press(".", keyCode: 47, .command, in: editor.window))
        XCTAssertEqual(after.cancelCount, 2, "⌘. is the same command.")
        XCTAssertEqual(editor.textView.string, "Some words")
        XCTAssertTrue(editor.window.firstResponder === editor.textView, "Typing goes on in the note.")
    }

    /// Text an input method is composing takes the key for itself.
    func testEscapeWhileTextIsBeingComposedIsTheInputMethods() async throws {
        let editor = try await makeEditor(text: "")
        editor.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.textView.hasMarkedText())
        editor.window.sendEvent(try press("\u{1B}", keyCode: 53, in: editor.window))
        XCTAssertTrue(editor.window.firstResponder === editor.textView)
    }

    // MARK: Paste

    private func makePasteboard(_ contents: [(NSPasteboard.PasteboardType, Data)]) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        addTeardownBlock { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        for (type, data) in contents { pasteboard.setData(data, forType: type) }
        return pasteboard
    }

    /// AppKit looks at the general pasteboard to answer for Paste, which holds whatever the person copied last: this process gets
    /// `pasteboard` for it until the test ends.
    private func useAsGeneral(_ pasteboard: NSPasteboard) throws {
        let method = try XCTUnwrap(class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general)))
        let answer: @convention(block) (AnyObject) -> NSPasteboard = { _ in pasteboard }
        let replacement = imp_implementationWithBlock(answer)
        let original = method_setImplementation(method, replacement)
        addTeardownBlock {
            method_setImplementation(method, original)
            imp_removeBlock(replacement)
        }
        XCTAssertTrue(NSPasteboard.general === pasteboard)
    }

    private func pasteMenu(for textView: MarkdownMacTextView) -> (menu: NSMenu, paste: NSMenuItem) {
        let paste = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        // Without a target the menu asks the key window's first responder, and a test's window is never key.
        paste.target = textView
        let menu = NSMenu()
        menu.addItem(paste)
        menu.update()
        return (menu, paste)
    }

    private static func picture(_ type: NSBitmapImageRep.FileType) throws -> Data {
        let representation = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(representation.representation(using: type, properties: [:]))
    }

    /// The dimmed item took ⌘V as well, and nothing was pasted.
    func testACopiedPictureAloneIsPastedByTheMenuAndItsShortcut() async throws {
        for (pasteboardType, fileType) in [(NSPasteboard.PasteboardType.png, NSBitmapImageRep.FileType.png), (.tiff, .tiff)] {
            let editor = try await makeEditor(text: "")
            defer { editor.tearDown() }
            var insertedExtensions: [String] = []
            editor.textView.insertAttachment = { _, _, fileExtension, _ in insertedExtensions.append(fileExtension) }
            let pasteboard = makePasteboard([(pasteboardType, try Self.picture(fileType))])
            try useAsGeneral(pasteboard)
            editor.textView.pastingPasteboard = pasteboard
            let (menu, paste) = pasteMenu(for: editor.textView)
            XCTAssertTrue(paste.isEnabled, "\(pasteboardType.rawValue) alone")
            XCTAssertTrue(menu.performKeyEquivalent(with: try press("v", keyCode: 9, .command, in: editor.window)))
            XCTAssertEqual(insertedExtensions, ["png"], "\(pasteboardType.rawValue) alone")
        }
    }

    func testPasteStaysDimmedWhereAPictureCannotGo() async throws {
        let editor = try await makeEditor(text: "")
        let picture = makePasteboard([(.png, try Self.picture(.png))])
        try useAsGeneral(picture)
        editor.textView.pastingPasteboard = picture
        editor.textView.insertAttachment = nil
        editor.textView.insertLinkToVaultFile = nil
        XCTAssertFalse(pasteMenu(for: editor.textView).paste.isEnabled, "The editor takes no attachments.")
        editor.textView.insertAttachment = { _, _, _, _ in }
        XCTAssertTrue(pasteMenu(for: editor.textView).paste.isEnabled)
        editor.textView.isEditable = false
        XCTAssertFalse(pasteMenu(for: editor.textView).paste.isEnabled, "The note cannot be written in.")
        editor.textView.isEditable = true
        picture.clearContents()
        XCTAssertFalse(pasteMenu(for: editor.textView).paste.isEnabled, "Nothing is copied.")
        picture.setString("Words", forType: .string)
        XCTAssertTrue(pasteMenu(for: editor.textView).paste.isEnabled, "Text is pasted as before.")
    }
}
#endif
