/**
 * File: PhoneKeyboardPanelLookHostedTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: The iPhone's writing panels as they look, after Obsidian 1.16's: 40-point keys centred in the panel, a
 *              soft cross for the cursor, faded keys that cannot apply, Aa and the block button lit in the accent,
 *              pictures of each panel in light and dark; and the Aa panel's text colour applied, shown and removed, and a
 *              colour picked once kept with the favorites.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class PhoneKeyboardPanelLookHostedTests: XCTestCase {
    private let host = PhoneKeyboardPanelTestHost()

    override func tearDown() async throws {
        host.close()
    }

    // MARK: Text colour

    func testTheTextColourKeyColoursTheWordShowsItAppliedAndTakesItAway() throws {
        var actions = EditorActions()
        let red = PaletteColor(name: "red", hex: "#e93147"), blue = PaletteColor(name: "blue", hex: "#086ddd")
        actions.textColors = [red, blue]
        let bar = try host.showBar(actions: actions)
        host.setNote("Some words here", cursorAfter: "Some wo")
        bar.togglePanel(.format)
        let panel = try XCTUnwrap(bar.panels?.formatPanel)
        let textColour = try host.key("Text Color", in: panel)
        XCTAssertTrue(textColour.isEnabled)
        XCTAssertFalse(textColour.isSelected)
        XCTAssertEqual(try host.key("Text Color Choice", in: panel).accessibilityValue, "Red", "The palette's first colour until another is chosen.")

        textColour.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(host.noteText, "Some ~={#e93147}words=~ here", "The word at the cursor, in the Colors syntax.")
        XCTAssertTrue(textColour.isSelected, "On coloured text the key is filled.")

        bar.applyTextColor(hex: blue.hex)
        XCTAssertEqual(host.noteText, "Some ~={#086ddd}words=~ here", "Another colour from the menu recolours the word without nesting.")
        XCTAssertEqual(try host.key("Text Color Choice", in: panel).accessibilityValue, "Blue")
        bar.applyTextColor(hex: "#3a7bd5")
        XCTAssertEqual(host.noteText, "Some ~={#3a7bd5}words=~ here", "A colour picked with Other Color…, kept as its hex.")
        XCTAssertEqual(try host.key("Text Color Choice", in: panel).accessibilityValue, "Blue", "The key writes the colour picked, named by its hue.")
        bar.applyTextColor(hex: blue.hex)

        textColour.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(host.noteText, "Some words here", "The filled key takes the colour away.")
        XCTAssertFalse(textColour.isSelected)

        host.setNote("Some words here", cursorAfter: "Some ")
        host.noteSelection = NSRange(location: 5, length: 10)
        bar.noteDidChange()
        textColour.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(host.noteText, "Some ~={#086ddd}words here=~", "A selection in the colour chosen last.")
        bar.removeTextColor()
        XCTAssertEqual(host.noteText, "Some words here", "The menu's Remove Color.")
    }

    // MARK: Highlight colour

    // Requested 2026-12-19 (#470): "colored text but not colored highlighting", from the keyboard too.
    func testTheHighlightKeyWritesTheColourChosenLastAndTakesTheHighlightAway() throws {
        let bar = try host.showBar()
        host.setNote("Some words here", cursorAfter: "Some wo")
        bar.togglePanel(.format)
        let panel = try XCTUnwrap(bar.panels?.formatPanel)
        let highlight = try host.key("Highlight", in: panel)
        XCTAssertEqual(try host.key("Highlight Color", in: panel).accessibilityValue, "Default", "The theme's own colour until another is chosen.")

        highlight.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(host.noteText, "Some ==words== here")
        XCTAssertTrue(highlight.isSelected)

        bar.applyHighlightColor(.red)
        XCTAssertEqual(host.noteText, "Some ==🔴words== here", "A colour from the menu recolours the highlight.")
        XCTAssertEqual(try host.key("Highlight Color", in: panel).accessibilityValue, "Red")
        XCTAssertEqual(highlight.accessibilityValue, "Red")

        highlight.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(host.noteText, "Some words here", "The filled key takes the coloured highlight away.")
        XCTAssertFalse(highlight.isSelected)
        highlight.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(host.noteText, "Some ==🔴words== here", "Again in the colour chosen last.")
    }

    private final class PaletteBox { var colors: [PaletteColor] = [] }

    // Asked 2026-12-03 from an iPhone: any colour once, or kept with the favorites, as the Pencil bar keeps them.
    func testAColourPickedOnceCanJoinTheFavoritesAndShowsInTheOpenBarsMenuAtOnce() throws {
        let palette = PaletteBox()
        palette.colors = [PaletteColor(name: "red", hex: "#e93147")]
        var actions = EditorActions()
        actions.textColors = palette.colors
        actions.readTextColors = { palette.colors }
        actions.addTextColor = { hex in palette.colors = FavoriteColorEditing.adding(hex: hex, to: palette.colors) }
        let bar = try host.showBar(actions: actions)
        host.setNote("Some words here", cursorAfter: "Some wo")
        bar.togglePanel(.format)
        bar.applyTextColor(hex: "#3a7bd5")
        XCTAssertEqual(host.noteText, "Some ~={#3a7bd5}words=~ here", "Coloured once, as its hex; the favorites unchanged.")
        XCTAssertEqual(bar.textColors.count, 1)
        try XCTUnwrap(bar.textColorMenuActions(presentingFrom: bar).addToFavorites)("#3a7bd5")
        XCTAssertEqual(bar.textColors.map(\.hex), ["#e93147", "#3a7bd5"], "The bar reads the favorites as they are now.")
        XCTAssertEqual(bar.shownPanel, .format)
    }

    func testWithoutColorsTheTextColourKeysAreFaded() throws {
        let bar = try host.showBar()
        bar.togglePanel(.format)
        let panel = try XCTUnwrap(bar.panels?.formatPanel)
        XCTAssertFalse(try host.key("Text Color", in: panel).isEnabled)
        XCTAssertFalse(try host.key("Text Color Choice", in: panel).isEnabled)
        XCTAssertTrue(try host.key("Highlight", in: panel).isEnabled, "Highlight needs no colour.")
    }

    // MARK: Proportions

    /// Each panel in light and dark, with what Obsidian's frames show: a heading and a mark filled, a list's block, the
    /// selection mode, a table's commands.
    func testThePanelsKeepObsidiansProportionsInLightAndDark() throws {
        var actions = EditorActions()
        actions.textColors = PaletteColor.defaultPalette
        actions.draw = {}
        for style in [UIUserInterfaceStyle.light, .dark] {
            let name = style == .dark ? "dark" : "light"
            let bar = try host.showBar(style: style, actions: actions)
            host.setNote("## Title with **bold** word", cursorAfter: "**bo")
            bar.togglePanel(.format)
            let panels = try XCTUnwrap(bar.panels)
            try checkTheAaPanel(panels.formatPanel, bar: bar)
            attach(named: "Aa panel, \(name)")

            host.setNote("- one\n- two", cursorAfter: "- t")
            bar.togglePanel(.blocks)
            try checkTheBlockPad(panels.blockPad)
            attach(named: "Block pad, \(name)")

            bar.toggleSelectionMode()
            XCTAssertEqual(panels.blockPad.linePad.style, .softCross, "In selection mode both pads are soft crosses.")
            attach(named: "Selection mode, \(name)")
            bar.toggleSelectionMode()

            host.setNote("| A | B |\n| --- | --- |\n| 1 | 2 |", cursorAfter: "| 1")
            XCTAssertFalse(try host.key("Move Column Left", in: panels.blockPad).isEnabled)
            attach(named: "Table pad, \(name)")
        }
    }

    // MARK: iPhone Duo open

    /// Sideways the open display has room for both pages: no page behind a swipe, no key twice, nothing across the fold.
    func testBothPagesStandSideBySideOnAWideDisplayWithEveryKeyOnce() throws {
        let host = PhoneKeyboardPanelTestHost(width: 951)
        defer { host.close() }
        var actions = EditorActions()
        actions.textColors = PaletteColor.defaultPalette
        actions.draw = {}
        let bar = try host.showBar(actions: actions)
        host.setNote("- one\n- **two** words", cursorAfter: "- **t")
        bar.togglePanel(.blocks)
        let panels = try XCTUnwrap(bar.panels)
        XCTAssertEqual(panels.arrangement, .bothPages)
        for label in ["Bold", "Text Color", "Heading 1", "Bulleted List", "Outdent", "Delete", "Return", "Callout"] {
            XCTAssertEqual(host.shownKeys(label, in: panels).count, 1, label)
        }
        XCTAssertTrue(try host.key("Bold", in: panels.formatPanel).isSelected, "The rows made again show the cursor's state.")
        let bold = try host.key("Bold", in: panels.formatPanel), lines = panels.blockPad.linePad!
        XCTAssertLessThan(bold.convert(bold.bounds, to: panels).maxX, 951 / 2)
        XCTAssertGreaterThan(lines.convert(lines.bounds, to: panels).minX, 951 / 2)
        XCTAssertEqual(try host.key("Heading 1", in: panels).convert(CGPoint.zero, to: panels).y,
                       try host.key("Bulleted List", in: panels).convert(CGPoint.zero, to: panels).y, accuracy: 1, "The two pages' rows are level.")
        attach(named: "Both pages", of: host)
        XCTAssertEqual([PhoneKeyboardBarButton.format, .blocks].map { button in bar.buttons[button]?.isSelected }, [true, true])
        bar.togglePanel(.format)
        XCTAssertNil(bar.shownPanel, "Either lit button brings the keyboard back.")
    }

    func testAPageAloneKeepsToTheMiddleOfAWiderDisplay() throws {
        let host = PhoneKeyboardPanelTestHost(width: 669)
        defer { host.close() }
        let bar = try host.showBar()
        for page in KeyboardPanelPage.allCases {
            bar.togglePanel(page)
            let panels = try XCTUnwrap(bar.panels)
            XCTAssertEqual(panels.arrangement, .onePage)
            let key = try host.key("Return", in: page == .format ? panels.formatPanel : panels.blockPad)
            XCTAssertEqual(key.convert(key.bounds, to: panels).maxX, (669 + KeyboardPanelArrangement.widestPageAlone) / 2 - KeyboardPanelMetrics.sideInset,
                           accuracy: 1, page.title)
            attach(named: "\(page.title) page upright on the open display", of: host)
        }
    }

    private func checkTheAaPanel(_ panel: KeyboardFormatPanel, bar: PhoneKeyboardBar) throws {
        let bold = try host.key("Bold", in: panel)
        XCTAssertEqual(bold.bounds.height, KeyboardPanelMetrics.keyHeight, accuracy: 0.5, "Keys of Obsidian's height.")
        XCTAssertTrue(bold.isSelected)
        let rowsTop = try host.key("Heading 1", in: panel).convert(CGPoint.zero, to: panel).y
        let rowsBottom = try host.key("Return", in: panel).convert(CGPoint(x: 0, y: KeyboardPanelMetrics.keyHeight), to: panel).y
        XCTAssertEqual((rowsTop + rowsBottom) / 2, panel.bounds.midY, accuracy: 1, "The rows are centred in the panel.")
        XCTAssertEqual(rowsBottom - rowsTop, 4 * KeyboardPanelMetrics.keyHeight + 3 * KeyboardPanelMetrics.rowGap, accuracy: 1)
        let format = try XCTUnwrap(bar.buttons[.format])
        XCTAssertTrue(format.isSelected)
        let litFill = try XCTUnwrap(format.configuration?.background.backgroundColor).resolvedColor(with: format.traitCollection)
        var alpha: CGFloat = 0
        litFill.getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertLessThan(alpha, 0.5, "The lit button sits on a pale capsule of the accent, not a dark fill.")
        let outdent = try host.key("Outdent", in: panel)
        XCTAssertFalse(outdent.isEnabled)
        let fadedFill = try XCTUnwrap(outdent.configuration?.background.backgroundColor).resolvedColor(with: outdent.traitCollection)
        fadedFill.getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertLessThan(alpha, 1, "A key that cannot apply fades its own fill.")
    }

    private func checkTheBlockPad(_ pad: KeyboardBlockPad) throws {
        pad.layoutIfNeeded()
        XCTAssertEqual(pad.cursorPad.style, .softCross)
        XCTAssertEqual(pad.cursorPad.cell, KeyboardPanelMetrics.keyHeight, accuracy: 1, "The cursor pad's arms are key-sized.")
        XCTAssertEqual(pad.linePad.style, .separateKeys(symbols: KeyboardDirectionPad.lineMoveSymbols))
        XCTAssertFalse(try host.key("Move Line Down", in: pad).isEnabled, "The last line.")
        XCTAssertTrue(try host.key("Bulleted List", in: pad).isSelected)
        let delete = try host.key("Delete", in: pad).convert(CGRect(x: 0, y: 0, width: 1, height: 1), to: pad)
        let cursorPadFrame = pad.cursorPad.frame
        XCTAssertGreaterThan(delete.minX, cursorPadFrame.midX, "Delete sits in the cursor pad's free corner.")
        XCTAssertGreaterThan(delete.minY, cursorPadFrame.midY)
    }

    private func attach(named name: String, of otherHost: PhoneKeyboardPanelTestHost? = nil) {
        guard let picture = (otherHost ?? host).picture() else { return }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
