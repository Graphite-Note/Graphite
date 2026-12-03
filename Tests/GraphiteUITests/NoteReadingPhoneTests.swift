/**
 * File: NoteReadingPhoneTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Opening and reading a note on the phone: the note's name shown once and without `.md`, the menu's Page
 *              Width, the Properties panel kept compact at the largest text sizes, and an icon kept beside its link.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import XCTest
#if os(macOS)
import AppKit
#endif
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NoteReadingPhoneTests: XCTestCase {
    private let note = try! VaultPath("Walks/Long walk.md")

    func testThePhoneNamesANoteOnceInItsTextAndLeavesTheBarEmpty() {
        let title = DocumentTitle.compactTitle("Long walk.md", openFile: note, noteNamedInItsText: note, isPhone: true)
        XCTAssertEqual(title, "")
    }

    func testWithoutTheInlineTitleThePhoneBarNamesTheNoteWithoutItsExtension() {
        // The file list's Show File Extensions writes "Long walk.md"; the note's title never carries `.md`.
        XCTAssertEqual(DocumentTitle.compactTitle("Long walk.md", openFile: note, noteNamedInItsText: nil, isPhone: true), "Long walk")
        XCTAssertEqual(DocumentTitle.compactTitle("Long walk", openFile: note, noteNamedInItsText: nil, isPhone: true), "Long walk")
    }

    func testOtherFilesAndOtherDevicesKeepTheNameAsTheFileListWritesIt() throws {
        let slides = try VaultPath("Slides.pdf")
        XCTAssertEqual(DocumentTitle.compactTitle("Slides.pdf", openFile: slides, noteNamedInItsText: nil, isPhone: true), "Slides.pdf")
        // An iPad window as narrow as a phone keeps its title.
        XCTAssertEqual(DocumentTitle.compactTitle("Long walk.md", openFile: note, noteNamedInItsText: note, isPhone: false), "Long walk.md")
        // The library shown as home names no document.
        XCTAssertEqual(DocumentTitle.compactTitle("", openFile: note, noteNamedInItsText: nil, isPhone: true), "")
    }

    func testANoteShownWithoutItsInlineTitleWhileAnotherHadOneIsNamedInTheBar() throws {
        let other = try VaultPath("Walks/Short walk.md")
        XCTAssertEqual(DocumentTitle.compactTitle("Long walk", openFile: note, noteNamedInItsText: other, isPhone: true), "Long walk")
    }

    func testThePhoneMenuNamesNarrowAndWideAsPageWidth() {
        XCTAssertEqual(NoteLineWidth.pageWidthTitle, "Page Width")
        XCTAssertEqual(NoteLineWidth.allCases.map(\.title), ["Narrow", "Wide"])
        XCTAssertEqual(NoteLineWidthPicker(title: NoteLineWidth.pageWidthTitle) { _ in .constant(.narrow) }.title, "Page Width")
        // The Format menus of the iPad and the Mac keep their Line Width.
        XCTAssertEqual(NoteLineWidthPicker { _ in .constant(.narrow) }.title, "Line Width")
    }

    func testPropertyNamesGoAboveTheirValuesAtTheAccessibilitySizes() {
        XCTAssertFalse(PropertyRow.stacksNameAboveValue(at: .large))
        XCTAssertFalse(PropertyRow.stacksNameAboveValue(at: .xxxLarge), "Up to the largest standard size, names stay beside their values.")
        XCTAssertTrue(PropertyRow.stacksNameAboveValue(at: .accessibility1))
        XCTAssertTrue(PropertyRow.stacksNameAboveValue(at: .accessibility5), "At the largest size the name wraps above its value, never cut.")
    }

    func testAnAnimatedJumpToAHeadingWaitsForTheSurfaceSpringToSettle() {
        // The stack's place is checked only once the spring has run, so its corrections do not cut the scroll short.
        XCTAssertGreaterThanOrEqual(MarkdownPreview.headingScrollAnimationDuration, .milliseconds(350))
        XCTAssertLessThan(MarkdownPreview.headingScrollAnimationDuration, .seconds(1))
    }

    #if os(macOS)
    /// The owner's iPhone, 2026-12-01: at the bottom of the guide's dashboards the icon of a link stood alone at the end of a
    /// line and its link started the next ("made up for the guide. 🧱" over "Building a dashboard"). The icon is joined to
    /// its link by a no-break space, so wherever the line wraps they stay together.
    func testAnIconBeforeALinkNeverStaysAloneAtTheEndOfALine() {
        func linesOfIconAndLink(separator: String, width: CGFloat) -> (icon: Int, link: Int) {
            let attachment = NSTextAttachment()
            attachment.bounds = CGRect(x: 0, y: -4, width: 20, height: 20)
            let text = NSMutableAttributedString(string: "This course is made up for the guide. ")
            text.append(NSAttributedString(attachment: attachment))
            text.append(NSAttributedString(string: separator + "Building a dashboard builds this page again."))
            text.addAttribute(.font, value: NSFont.systemFont(ofSize: 16), range: NSRange(location: 0, length: text.length))
            let storage = NSTextStorage(attributedString: text)
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: width, height: 10_000))
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            layout.ensureLayout(for: container)
            let iconLocation = (text.string as NSString).range(of: "\u{FFFC}").location
            func line(ofCharacter location: Int) -> Int {
                Int(layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: location), effectiveRange: nil).minY)
            }
            return (line(ofCharacter: iconLocation), line(ofCharacter: iconLocation + 2))
        }
        let widths = stride(from: CGFloat(200), through: 420, by: 2)
        XCTAssertTrue(widths.contains { width in let lines = linesOfIconAndLink(separator: " ", width: width); return lines.icon != lines.link },
                      "With a plain space some width parts the icon from its link")
        for width in widths {
            let lines = linesOfIconAndLink(separator: NoteIconInlineAddress.separator, width: width)
            XCTAssertEqual(lines.icon, lines.link, "At \(width) points the icon and its link share a line")
        }
    }
    #endif
}
