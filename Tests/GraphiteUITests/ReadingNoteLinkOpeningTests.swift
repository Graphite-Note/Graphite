/**
 * File: ReadingNoteLinkOpeningTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The reading view's links to notes open where the keys held say (⌘ a new tab, ⌥⌘ the other side, ⇧⌥⌘ a new
 *              window), and on the Mac their menu offers Open Link, Open in New Tab, Open to the Right and Open in New Window.
 *              Their interactions join the pictures' in the text without taking the pictures' links, and a Mac menu item
 *              of the text runs its action when chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#endif
import XCTest
@testable import Textual
import GraphiteCore
@testable import GraphiteUI

/// Reported on 2026-12-06 (#220): "open in a new tab isn't working on Mac". A ⌘-click on a link in the reading view opened
/// the note in the same tab, and its right-click menu offered nothing to open it elsewhere.
@MainActor
final class ReadingNoteLinkOpeningTests: XCTestCase {
    private var opened: [(target: String, isWiki: Bool, placement: GraphiteUI.TabPlacement)] = []

    private var opening: ReadingNoteLinkOpening {
        ReadingNoteLinkOpening(otherSideTitle: { "Open to the Left" }) { [weak self] target, isWiki, placement in self?.opened.append((target, isWiki, placement)) }
    }

    private func link(_ target: String, isWiki: Bool = true) throws -> URL {
        try XCTUnwrap(URL(string: GraphiteOpenLink.markdownDestination(target: target, isWiki: isWiki)))
    }

    func testAClickWithKeysOpensTheNoteWhereTheySayAsInLivePreview() throws {
        XCTAssertTrue(opening.open(try link("Lecture notes"), clickedWith: .command))
        XCTAssertTrue(opening.open(try link("Glossary.md", isWiki: false), clickedWith: [.command, .option]))
        XCTAssertTrue(opening.open(try link("Lecture notes"), clickedWith: [.command, .option, .shift]))
        XCTAssertEqual(opened.map(\.placement), [.newTab, .otherGroup, .newWindow])
        XCTAssertEqual(opened.map(\.target), ["Lecture notes", "Glossary.md", "Lecture notes"])
        XCTAssertEqual(opened.map(\.isWiki), [true, false, true], "A Markdown link's target stays relative to its note.")
    }

    func testOtherClicksAndOtherLinksAreLeftToTheText() throws {
        XCTAssertFalse(opening.open(try link("Lecture notes"), clickedWith: .shift), "No ⌘: followed as a plain click.")
        XCTAssertFalse(opening.open(try link("#Intro"), clickedWith: .command), "A heading of the note scrolls; the note opens in one tab.")
        XCTAssertFalse(opening.open(try XCTUnwrap(URL(string: GraphiteOpenLink.tagDestination(name: "exam"))), clickedWith: .command))
        XCTAssertFalse(opening.open(try XCTUnwrap(URL(string: "https://example.com")), clickedWith: .command))
        XCTAssertTrue(opened.isEmpty)
    }

    func testTheMacsMenuOffersEveryPlaceAndOnlyForNoteLinks() throws {
        let entries = opening.menuEntries(for: try link("Lecture notes"))
        #if os(macOS)
        XCTAssertEqual(entries.map(\.title), ["Open Link", "Open in New Tab", "Open to the Left", "Open in New Window"])
        entries[1].open()
        XCTAssertEqual(opened.map(\.placement), [.newTab])
        #else
        XCTAssertTrue(entries.isEmpty, "A long press on the iPad keeps what it did.")
        #endif
        XCTAssertTrue(opening.menuEntries(for: try XCTUnwrap(URL(string: "https://example.com"))).isEmpty)
    }

    /// Its menu had only what copies: nothing opened the page (seen 2026-12-23).
    func testAWebLinksMenuOpensItAndCopiesItsAddressAsTheEditorsDoes() throws {
        let titles = opening.menuItems(for: try XCTUnwrap(URL(string: "HTTPS://example.com/page"))).map(\.title)
        #if os(macOS)
        XCTAssertEqual(titles, ["Open Link", "Copy Link"])
        #else
        XCTAssertTrue(titles.isEmpty)
        #endif
        XCTAssertTrue(opening.menuItems(for: try XCTUnwrap(URL(string: GraphiteOpenLink.tagDestination(name: "exam")))).isEmpty)
    }

    func testThePicturesAndTheNotesInteractionsEachAnswerTheirOwnLinks() throws {
        let zoomLink = try XCTUnwrap(GraphiteOpenLink.zoomedImageLink(path: try VaultPath("Pictures/figure.png")))
        var picturesOpened: [URL] = []
        let pictures = TextLinkInteractions(menuItems: { location in
            location == zoomLink ? [TextLinkMenuItem(title: "Zoom In", systemImage: "plus.magnifyingglass") {}] : []
        }, openWithModifiers: { location, _ in
            guard location == zoomLink else { return false }
            picturesOpened.append(location)
            return true
        })
        let combined = try XCTUnwrap(TextLinkInteractions.combining([pictures, opening.textLinkInteractions]))
        XCTAssertEqual(combined.menuItems(zoomLink).map(\.title), ["Zoom In"])
        XCTAssertTrue(combined.openWithModifiers(zoomLink, .command))
        XCTAssertEqual(picturesOpened, [zoomLink])
        XCTAssertTrue(opened.isEmpty, "The picture's link is not a note's.")
        XCTAssertTrue(combined.openWithModifiers(try link("Lecture notes"), .command))
        XCTAssertEqual(opened.map(\.placement), [.newTab])
        XCTAssertNil(TextLinkInteractions.combining([nil, nil]))
    }

    #if os(macOS)
    /// Choosing an entry of the reading view's right-click menu did nothing: its item's selector was NSObject's
    /// `performSelector:` (Textual patch 24).
    func testAMacMenuItemOfTheTextRunsItsActionWhenChosen() throws {
        // NSMenu runs an item's action only once the application exists; run alone, no earlier test had made it.
        _ = NSApplication.shared
        var chosen: [String] = []
        let menu = NSMenu()
        for title in ["Open", "Open in New Tab"] {
            menu.addItem(TextLinkMenuItemTarget.menuItem(for: TextLinkMenuItem(title: title, systemImage: "doc") { chosen.append(title) }))
        }
        XCTAssertEqual(menu.items.map { item in item.action.map(NSStringFromSelector) }, ["performLinkMenuItem:", "performLinkMenuItem:"])
        menu.performActionForItem(at: 1)
        XCTAssertEqual(chosen, ["Open in New Tab"])
    }
    #endif

    /// A copy had `graphite://open?target=…` for a note, a tag, a footnote and a picture, which nothing else follows, and
    /// pasted into a note it stayed one; the lines of a paragraph ran together in the plain text.
    func testACopyNamesNotesAndKeepsTheLinesOfAParagraph() throws {
        let markdown = "Read [Lecture 1](\(GraphiteOpenLink.markdownDestination(target: "Lecture 1"))) and "
            + "[the plan](\(GraphiteOpenLink.markdownDestination(target: "../Plan.md#Part two", isWiki: false))),  \n"
            + "in 2019[1](\(GraphiteOpenLink.footnoteDestination(number: RenderedFootnote.linkNumber(of: 1, embeddedNoteOrdinal: 2)))) "
            + "[#exam](\(GraphiteOpenLink.tagDestination(name: "exam"))) on [the web](https://example.org)"
        let attributed = try AttributedStringMarkdownParser(baseURL: nil).attributedString(for: markdown)
        let formatter = Formatter(attributed) { location in TextCopiedLink(GraphiteOpenLink.copiedLink(for: location)) }
        XCTAssertEqual(formatter.plainText(), "Read Lecture 1 and the plan,\nin 2019[1] #exam on the web")
        let html = formatter.html()
        XCTAssertFalse(html.contains("graphite:"), html)
        XCTAssertEqual(HTMLToMarkdown.markdown(from: html),
                       "Read [[Lecture 1]] and [the plan](../Plan.md#Part%20two),  \nin 2019[1] #exam on [the web](https://example.org)")
    }
}
