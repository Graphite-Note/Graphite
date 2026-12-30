/**
 * File: PhoneKeyboardBarHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The iPhone's keyboard bar and writing panels in a window: seven fixed buttons in a glass capsule with
 *              Hide Keyboard apart, Undo and Redo faded with nothing to do, the block button naming the block, the panels in
 *              the keyboard's place, the Aa panel's headings and marks, the block pad's moves, selection mode and a
 *              table's commands, Link to Note's menu on a link, the keyboard's click on each tap and the commit haptic
 *              on each tap that changes the note, and Attach's menu after Bases is turned on or off with the note open.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PhoneKeyboardBarHostedTests: XCTestCase {
    private var window: UIWindow?
    private var noteText: NSString = ""
    private var noteSelection = NSRange(location: 0, length: 0)
    private var ranCommands: [EditorCommand] = []
    private var presentedPanels: [UIView?] = []
    private var clickCount = 0

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    // MARK: The bar

    func testSevenFixedButtonsInAGlassCapsuleWithHideKeyboardApartInLightAndDark() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let bar = try showBar(width: 402, style: style)
            XCTAssertEqual(bar.buttonRow.arrangedSubviews.compactMap(\.accessibilityLabel),
                           ["Attach", "Commands", "Link to Note", "Undo", "Redo", "Format", "Blocks"])
            XCTAssertTrue(descendants(of: bar, matching: UIScrollView.self).isEmpty, "The bar never scrolls.")
            XCTAssertTrue(bar.glass.effect is UIGlassEffect)
            XCTAssertTrue(bar.hideKeyboardGlass.effect is UIGlassEffect)
            let barFrame = bar.glass.convert(bar.glass.bounds, to: bar)
            let hideFrame = bar.hideKeyboardGlass.convert(bar.hideKeyboardGlass.bounds, to: bar)
            XCTAssertEqual(barFrame.minX, PhoneKeyboardBar.sideMargin, accuracy: 0.5)
            XCTAssertEqual(hideFrame.maxX, bar.bounds.width - PhoneKeyboardBar.sideMargin, accuracy: 0.5)
            XCTAssertEqual(hideFrame.width, hideFrame.height, accuracy: 0.5, "Hide Keyboard is round.")
            XCTAssertGreaterThan(hideFrame.minX, barFrame.maxX, "Hide Keyboard stands apart from the capsule.")
            let hideKeyboard = try button("Hide Keyboard", in: bar)
            XCTAssertTrue(hideKeyboard.isDescendant(of: bar.hideKeyboardGlass))
            XCTAssertEqual(hideKeyboard.configuration?.image?.isSymbolImage, true)
            XCTAssertEqual(hideKeyboard.configuration?.image?.description.contains("keyboard.chevron.compact.down"), true,
                           "Hide Keyboard is the system's keyboard-down symbol, not an ×.")
            for view in bar.buttonRow.arrangedSubviews {
                let frame = view.convert(view.bounds, to: bar)
                XCTAssertGreaterThanOrEqual(frame.width, 40, "\(view.accessibilityLabel ?? ""): a whole button.")
                XCTAssertLessThanOrEqual(frame.maxX, barFrame.maxX + 0.5, "\(view.accessibilityLabel ?? ""): inside the capsule.")
            }
            attachPicture(of: window ?? bar, named: "iPhone keyboard bar, \(style == .dark ? "dark" : "light")")
        }
    }

    /// No button moves with the context: a list, a table and a link at the cursor leave every frame where it was.
    func testNoButtonMovesInAListATableOrALink() throws {
        noteText = "Plain line"
        let bar = try showBar(width: 375)
        let framesBefore = bar.buttonRow.arrangedSubviews.map { view in view.convert(view.bounds, to: bar) }
        for (text, cursorAt) in [("- [ ] milk", "mil"), ("| A | B |\n| --- | --- |\n| 1 | 2 |", "| 2"), ("See [[Recipes]] now", "Recip")] {
            setNote(text, cursorAfter: cursorAt, in: bar)
            bar.layoutIfNeeded()
            XCTAssertEqual(bar.buttonRow.arrangedSubviews.map { view in view.convert(view.bounds, to: bar) }, framesBefore, text)
        }
    }

    /// HUNT-1910: Undo looked usable in a note that was only opened.
    func testUndoAndRedoAreFadedWhileTheyHaveNothingToDo() throws {
        let history = UndoManager()
        let bar = try showBar(width: 402, history: { history })
        let undo = try button("Undo", in: bar), redo = try button("Redo", in: bar)
        XCTAssertFalse(undo.isEnabled)
        XCTAssertFalse(redo.isEnabled)
        history.registerUndo(withTarget: self) { target in history.registerUndo(withTarget: target) { _ in } }
        bar.noteDidChange()
        XCTAssertTrue(undo.isEnabled, "Also while the change's group is still open, as it is right after a key.")
        XCTAssertFalse(redo.isEnabled)
        history.undo()
        bar.noteDidChange()
        XCTAssertFalse(undo.isEnabled)
        XCTAssertTrue(redo.isEnabled)
        redo.sendActions(for: .primaryActionTriggered)
        guard case .redo = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
    }

    func testTheBlockButtonNamesTheBlockAtTheCursor() throws {
        let bar = try showBar(width: 402)
        let blocks = try button("Blocks", in: bar)
        let cases: [(String, String, String, String?)] = [
            ("Plain words", "Plain", "Paragraph", "paragraphsign"), ("## Title", "Ti", "Heading 2", nil), ("- item", "it", "Bulleted List", "list.bullet"),
            ("1. first", "fi", "Numbered List", "list.number"), ("- [ ] task", "ta", "Checklist", "checklist"), ("> words", "wo", "Quote", "text.quote"),
            ("| A | B |\n| --- | --- |\n| 1 | 2 |", "| 1", "Table", "tablecells"),
        ]
        for (text, cursorAt, value, symbol) in cases {
            setNote(text, cursorAfter: cursorAt, in: bar)
            XCTAssertEqual(blocks.accessibilityValue, value)
            if let symbol {
                XCTAssertEqual(KeyboardBarSelectionState.state(in: noteText, selection: noteSelection).block.systemImage, symbol, value)
                XCTAssertNotNil(blocks.configuration?.image, value)
                XCTAssertNil(blocks.configuration?.attributedTitle, value)
            } else {
                XCTAssertEqual(blocks.configuration?.attributedTitle.map { title in String(title.characters) }, "H2")
            }
        }
    }

    func testOnALinkLinkToNoteOffersOpenOpenInNewTabAndRemove() throws {
        let bar = try showBar(width: 402)
        let link = try button("Link to Note", in: bar)
        XCTAssertFalse(link.showsMenuAsPrimaryAction)
        link.sendActions(for: .primaryActionTriggered)
        guard case .insertWikilink = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        setNote("See [[Recipes]] now", cursorAfter: "Recip", in: bar)
        XCTAssertEqual(link.accessibilityLabel, "Link Options")
        XCTAssertTrue(link.showsMenuAsPrimaryAction)
        let items = try XCTUnwrap(link.menu).children
        XCTAssertEqual(items.compactMap { item in (item as? UIAction)?.title }, ["Open Link", "Open in New Tab"])
        XCTAssertEqual((items.last as? UIMenu)?.children.compactMap { item in (item as? UIAction)?.title }, ["Remove Link"])
        setNote("Plain line", cursorAfter: "Pl", in: bar)
        XCTAssertEqual(link.accessibilityLabel, "Link to Note")
        XCTAssertFalse(link.showsMenuAsPrimaryAction)
    }

    func testAttachOpensTheAddMenuAndCommandsTheCommandPalette() throws {
        var paletteOpenings = 0
        var actions = EditorActions()
        actions.openCommandPalette = { paletteOpenings += 1 }
        let bar = try showBar(width: 402, actions: actions)
        let attach = try button("Attach", in: bar)
        XCTAssertTrue(attach.showsMenuAsPrimaryAction)
        XCTAssertTrue(try XCTUnwrap(attach.menu).children.flatMap { section in (section as? UIMenu)?.children ?? [] }
            .contains { item in (item as? UIAction)?.title == "Link to Note" })
        try button("Commands", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(paletteOpenings, 1)
        XCTAssertEqual(clickCount, 1, "Commands clicks as a key does.")
        XCTAssertFalse(try button("Commands", in: try showBar(width: 402)).isEnabled, "No palette: Commands is faded.")
    }

    /// The open note's editor makes its bar once: the menu follows Bases without the note being opened again.
    func testAttachOffersBaseAsSoonAsBasesIsTurnedOnInTheOpenNoteAndNoLongerOnceItIsOff() async throws {
        // The bar with the Add menu is the iPhone's; the iPad's row has none.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let vault = try TemporaryVault.make(prefix: "PhoneKeyboardBarHosted", files: ["Note.md": "Words"], for: self)
        let store = VaultStore(root: vault.root)
        let path = try VaultPath("Note.md")
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        let editor = NativeMarkdownEditor.Coordinator(session: session, configuration: EditorConfiguration())
        let textView = MarkdownTextView()
        func attachMenuTitles() throws -> [String] {
            editor.updateKeyboardToolbar(of: textView)
            let bar = try XCTUnwrap(textView.inputAccessoryView as? PhoneKeyboardBar)
            let sections = try XCTUnwrap(try button("Attach", in: bar).menu).children
            return sections.flatMap { section in (section as? UIMenu)?.children ?? [] }.compactMap { item in (item as? UIAction)?.title }
        }
        editor.actions.offersBase = false
        XCTAssertEqual(try attachMenuTitles(), ["Link to Note", "Table"])
        let barWithoutBase = textView.inputAccessoryView
        XCTAssertEqual(try attachMenuTitles(), ["Link to Note", "Table"])
        XCTAssertTrue(textView.inputAccessoryView === barWithoutBase, "Nothing changed: the bar stays.")
        editor.actions.offersBase = true
        XCTAssertEqual(try attachMenuTitles(), ["Link to Note", "Table", "Base"], "Bases was turned on.")
        editor.actions.offersBase = false
        XCTAssertEqual(try attachMenuTitles(), ["Link to Note", "Table"], "Bases was turned off.")
    }

    // MARK: The panels in the keyboard's place

    func testAaAndTheBlockButtonShowThePanelsAndTheLitButtonBringsTheKeyboardBack() throws {
        let bar = try showBar(width: 402)
        let format = try button("Format", in: bar)
        let blocks = try button("Blocks", in: bar)
        format.sendActions(for: .primaryActionTriggered)
        let panels = try XCTUnwrap(presentedPanels.last as? KeyboardPanelsView)
        XCTAssertTrue(format.isSelected, "Aa lights while its panel shows.")
        XCTAssertFalse(blocks.isSelected)
        XCTAssertEqual(panels.shownPage, .format)
        XCTAssertEqual(panels.intrinsicContentSize.height, KeyboardPanelHeight.fallback, "No keyboard seen yet: the upright keyboard's height.")
        attachPicture(of: window ?? bar, named: "Aa panel")
        blocks.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(presentedPanels.last! === panels, "One view, turned to its second page.")
        XCTAssertEqual(panels.shownPage, .blocks)
        XCTAssertTrue(blocks.isSelected)
        XCTAssertFalse(format.isSelected)
        attachPicture(of: window ?? bar, named: "Block pad")
        bar.panelsDidTurn(to: .format)
        XCTAssertTrue(format.isSelected, "A swipe back lights Aa.")
        format.sendActions(for: .primaryActionTriggered)
        XCTAssertNil(presentedPanels.last!, "The lit button again: the keyboard comes back.")
        XCTAssertFalse(format.isSelected)
        XCTAssertFalse(blocks.isSelected)
    }

    /// The panel is the text view's input view while it shows; a tap on the text and Hide Keyboard both end it.
    func testTheTextViewTakesThePanelAsItsInputViewAndGivesItBack() async throws {
        // Only the iPhone's text view has this bar above its keyboard.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let window = try makeWindow(width: 402)
        let textView = MarkdownTextView()
        textView.text = "Some words"
        textView.frame = CGRect(x: 0, y: 0, width: 402, height: 300)
        window.rootViewController?.view.addSubview(textView)
        let feedback = KeyboardBarFeedback(click: {}, playsHaptics: false)
        textView.makeKeyboardToolbar = { [weak textView] in
            PhoneKeyboardBar(actions: EditorActions(), feedback: feedback, readNote: { (textView?.text as NSString? ?? "", textView?.selectedRange ?? NSRange()) },
                             presentPanel: { panel in textView?.showKeyboardPanel(panel) }) { _ in }
        }
        let bar = try XCTUnwrap(textView.inputAccessoryView as? PhoneKeyboardBar)
        bar.togglePanel(.blocks)
        XCTAssertTrue(textView.inputView is KeyboardPanelsView)
        textView.returnToKeyboardFromPanel()
        try await waitUntil("a tap on the text brings the keyboard back, once the panel has sunk") { textView.inputView == nil }
        XCTAssertNil(bar.shownPanel)
        bar.togglePanel(.format)
        XCTAssertNotNil(textView.inputView)
        textView.keyboardPanelDidClose()
        XCTAssertNil(textView.inputView, "Hidden with a panel up, the next edit starts with the keyboard.")
        XCTAssertFalse(try button("Format", in: bar).isSelected)
    }

    // MARK: The Aa panel

    func testTheAaPanelFillsTheHeadingAndMarksAndRunsItsKeys() throws {
        let bar = try showBar(width: 402)
        setNote("## Title with **bold** word", cursorAfter: "**bo", in: bar)
        bar.togglePanel(.format)
        let panel = try XCTUnwrap(bar.panels?.formatPanel)
        XCTAssertTrue(try key("Heading 2", in: panel).isSelected)
        XCTAssertFalse(try key("Body", in: panel).isSelected)
        XCTAssertTrue(try key("Bold", in: panel).isSelected)
        XCTAssertFalse(try key("Italic", in: panel).isSelected)
        for label in ["Heading 1", "Heading 5", "Strikethrough", "Code", "Highlight", "Highlight Color", "Text Color", "Text Color Choice", "Bulleted List", "Numbered List",
                      "Checklist", "Outdent", "Indent", "Delete", "Link", "Embed", "Math", "Footnote", "Return"] {
            XCTAssertNoThrow(try key(label, in: panel), label)
        }
        try key("Heading 3", in: panel).sendActions(for: .primaryActionTriggered)
        guard case .heading(3) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        try key("Body", in: panel).sendActions(for: .primaryActionTriggered)
        guard case .heading(2) = ranCommands.last else { return XCTFail("Body takes the line's own level off: ran \(ranCommands)") }
        try key("Italic", in: panel).sendActions(for: .primaryActionTriggered)
        guard case .wrap("*", "*") = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertFalse(try key("Text Color Choice", in: panel).isEnabled, "Without Colors there is no colour to choose.")
    }

    func testOutdentAndIndentAreFadedWhereTheyCannotApply() throws {
        let bar = try showBar(width: 402)
        setNote("- one\n- two", cursorAfter: "- o", in: bar)
        bar.togglePanel(.format)
        let panel = try XCTUnwrap(bar.panels?.formatPanel)
        XCTAssertFalse(try key("Outdent", in: panel).isEnabled)
        XCTAssertFalse(try key("Indent", in: panel).isEnabled, "The first item has no item above to go under.")
        setNote("- one\n- two", cursorAfter: "- t", in: bar)
        XCTAssertTrue(try key("Indent", in: panel).isEnabled)
        XCTAssertTrue(try key("Bulleted List", in: panel).isSelected)
        setNote("- one\n\t- two", cursorAfter: "- t", in: bar)
        XCTAssertTrue(try key("Outdent", in: panel).isEnabled)
        XCTAssertFalse(try key("Indent", in: panel).isEnabled)
    }

    // MARK: The block pad

    func testTheBlockPadMovesAndIndentsLinesAndInsertsBlocks() throws {
        let bar = try showBar(width: 402)
        setNote("- one\n- two", cursorAfter: "- t", in: bar)
        bar.togglePanel(.blocks)
        let pad = try XCTUnwrap(bar.panels?.blockPad)
        XCTAssertTrue(try key("Move Line Up", in: pad).isEnabled)
        XCTAssertFalse(try key("Move Line Down", in: pad).isEnabled, "The last line.")
        XCTAssertTrue(try key("Indent", in: pad).isEnabled)
        XCTAssertFalse(try key("Outdent", in: pad).isEnabled)
        XCTAssertTrue(try key("Bulleted List", in: pad).isSelected)
        XCTAssertTrue(try key("Move Line Up", in: pad).accessibilityActivate())
        guard case .moveLinesUp = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertTrue(try key("Indent", in: pad).accessibilityActivate())
        guard case .indent = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertTrue(try key("Cursor Left", in: pad).accessibilityActivate())
        guard case .key(.moveCursor(.left)) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        try key("Code Block", in: pad).sendActions(for: .primaryActionTriggered)
        guard case .insertCodeBlock = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        try key("Delete Block", in: pad).sendActions(for: .primaryActionTriggered)
        guard case .deleteBlock = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertFalse(try key("Drawing", in: pad).isEnabled, "Drawings off: no drawing to add.")
    }

    /// An arrow held repeats: once at the touch, again after 0.4 s, then every 0.08 s; let go, it stops.
    func testAnArrowActsAtTheTouchAndStopsWhenLetGo() throws {
        let bar = try showBar(width: 402)
        setNote("abcdef", cursorAfter: "abc", in: bar)
        bar.togglePanel(.blocks)
        let left = try key("Cursor Left", in: XCTUnwrap(bar.panels?.blockPad))
        XCTAssertEqual(KeyboardPanelKey.repeatDelay, 0.4)
        XCTAssertEqual(KeyboardPanelKey.repeatInterval, 0.08)
        left.sendActions(for: .touchDown)
        XCTAssertEqual(ranCommands.count, 1, "Once at the touch.")
        left.sendActions(for: .touchUpInside)
        XCTAssertEqual(ranCommands.count, 1, "Let go: no second move.")
    }

    func testSelectionModeMovesTheEdgesSelectsBlockThenAllCopiesAndDeletes() throws {
        let bar = try showBar(width: 402)
        setNote("one two\nthree", cursorAfter: "on", in: bar)
        bar.togglePanel(.blocks)
        let pad = try XCTUnwrap(bar.panels?.blockPad)
        try key("Selection Mode", in: pad).sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(try key("Selection Mode", in: pad).isSelected)
        XCTAssertFalse(try key("Copy", in: pad).isEnabled, "Nothing selected: nothing to copy.")
        XCTAssertFalse(try key("Delete Selection", in: pad).isEnabled)
        XCTAssertTrue(try key("Selection Start Left", in: pad).accessibilityActivate())
        guard case .key(.moveSelectionEdge(.start, .left)) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertTrue(try key("Selection End Down", in: pad).accessibilityActivate())
        guard case .key(.moveSelectionEdge(.end, .down)) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }

        onRun = { [unowned self] command in
            if case .key(.selectBlock) = command { noteSelection = NSRange(location: 0, length: 7) }
            if case .key(.selectAll) = command { noteSelection = NSRange(location: 0, length: noteText.length) }
        }
        try key("Select Block", in: pad).sendActions(for: .primaryActionTriggered)
        guard case .key(.selectBlock) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        let selectAll = try key("Select All", in: pad)
        XCTAssertTrue(try key("Copy", in: pad).isEnabled)
        selectAll.sendActions(for: .primaryActionTriggered)
        guard case .key(.selectAll) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertEqual(selectAll.accessibilityLabel, "Select Block", "After Select All the key selects a block again.")
        try key("Copy", in: pad).sendActions(for: .primaryActionTriggered)
        guard case .key(.copySelection) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        try key("Delete Selection", in: pad).sendActions(for: .primaryActionTriggered)
        guard case .deleteSelection = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        attachPicture(of: window ?? bar, named: "Selection mode")
        try key("Selection Mode", in: pad).sendActions(for: .primaryActionTriggered)
        XCTAssertFalse(bar.isSelectionMode)
        XCTAssertNoThrow(try key("Cursor Left", in: pad), "The right pad moves the cursor again.")
    }

    func testInATableTheBlockPadOffersTheTablesCommands() throws {
        let bar = try showBar(width: 402)
        setNote("| A | B |\n| --- | --- |\n| 1 | 2 |", cursorAfter: "| 1", in: bar)
        bar.togglePanel(.blocks)
        let pad = try XCTUnwrap(bar.panels?.blockPad)
        for label in ["Add Row Above", "Add Row Below", "Delete Row", "Add Column To The Left", "Add Column To The Right", "Delete Column",
                      "Align Left", "Align Center", "Align Right", "Duplicate Row", "Duplicate Column", "Sort by Column"] {
            XCTAssertNoThrow(try key(label, in: pad), label)
        }
        XCTAssertTrue(try key("Move Row Up", in: pad).isEnabled, "As the table's own cell menu allows it.")
        XCTAssertFalse(try key("Move Column Left", in: pad).isEnabled, "The first column.")
        XCTAssertTrue(try key("Move Column Right", in: pad).isEnabled)
        try key("Add Row Below", in: pad).sendActions(for: .primaryActionTriggered)
        guard case .tableCell(.addRowBelow) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertTrue(try key("Move Column Right", in: pad).accessibilityActivate())
        guard case .tableCell(.moveColumnRight) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        attachPicture(of: window ?? bar, named: "Block pad in a table")
    }

    // MARK: Feedback

    func testEveryTapClicksAsAKey() throws {
        let bar = try showBar(width: 402)
        XCTAssertTrue(bar.enableInputClicksWhenVisible, "The keyboard's click plays for the bar's taps.")
        try button("Undo", in: bar).sendActions(for: .primaryActionTriggered)
        try button("Format", in: bar).sendActions(for: .primaryActionTriggered)
        try key("Bold", in: XCTUnwrap(bar.panels?.formatPanel)).sendActions(for: .primaryActionTriggered)
        try button("Hide Keyboard", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(clickCount, 4)
        XCTAssertTrue(try XCTUnwrap(bar.panels).enableInputClicksWhenVisible)
        guard case .dismissKeyboard = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
    }

    /// The light commit haptic plays for a tap that changes the note and for none that only moves, shows or hides;
    /// the player is the bar's own, with a clock that lets every tap through the 25-a-second pacing.
    func testATapThatChangesTheNotePlaysTheCommitHapticAndOtherTapsPlayNone() throws {
        let bar = try showBar(width: 402, playsHaptics: true)
        var played: [HapticFeedbackKind] = []
        var seconds: Double = 0
        bar.hapticPlayer = HapticPlayer(view: bar, currentSeconds: {
            seconds += 1
            return seconds
        }, output: { kind, view, _ in
            XCTAssertTrue(view === bar, "Played from the bar.")
            played.append(kind)
        })
        try button("Undo", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played, [.lightImpact], "Undo changes the note.")
        try button("Format", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played.count, 1, "Showing the Aa panel changes nothing.")
        try key("Bold", in: XCTUnwrap(bar.panels?.formatPanel)).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played, [.lightImpact, .lightImpact], "Bold changes the note.")
        try button("Blocks", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(try key("Cursor Left", in: XCTUnwrap(bar.panels?.blockPad)).accessibilityActivate())
        guard case .key(.moveCursor(.left)) = ranCommands.last else { return XCTFail("Ran \(ranCommands)") }
        XCTAssertEqual(played.count, 2, "Moving the cursor changes nothing.")
        try button("Hide Keyboard", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played.count, 2, "Hiding the keyboard changes nothing.")
        XCTAssertEqual(clickCount, 6, "Each tap still clicks.")
    }

    func testWithoutHapticsTheBarPlaysNoneAndStillClicks() throws {
        let bar = try showBar(width: 402)
        var played = 0
        bar.hapticPlayer = HapticPlayer(view: bar, currentSeconds: { Double(played + 1) }, output: { _, _, _ in played += 1 })
        try button("Undo", in: bar).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played, 0, "A bar made without haptics, as the tests' and previews' are, plays none.")
        XCTAssertEqual(clickCount, 1)
    }

    // MARK: Hosting

    private var onRun: ((EditorCommand) -> Void)?

    private func setNote(_ text: String, cursorAfter prefix: String, in bar: PhoneKeyboardBar) {
        noteText = text as NSString
        noteSelection = NSRange(location: noteText.range(of: prefix).location + (prefix as NSString).length, length: 0)
        bar.noteDidChange()
    }

    private func makeWindow(width: CGFloat, style: UIUserInterfaceStyle = .light) throws -> UIWindow {
        window?.isHidden = true
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 520)
        window.overrideUserInterfaceStyle = style
        window.traitOverrides.horizontalSizeClass = .compact
        let controller = UIViewController()
        controller.view.backgroundColor = .systemBackground
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return window
    }

    private func showBar(width: CGFloat, style: UIUserInterfaceStyle = .light, actions: EditorActions = EditorActions(),
                         playsHaptics: Bool = false, history: @escaping () -> UndoManager? = { nil }) throws -> PhoneKeyboardBar {
        let window = try makeWindow(width: width, style: style)
        let view = try XCTUnwrap(window.rootViewController?.view)
        let feedback = KeyboardBarFeedback(click: { [weak self] in self?.clickCount += 1 }, playsHaptics: playsHaptics)
        let bar = PhoneKeyboardBar(actions: actions, feedback: feedback, readNote: { [unowned self] in (self.noteText, self.noteSelection) },
                                   history: history, presentPanel: { [weak self, weak view] panel in
                                       self?.presentedPanels.append(panel)
                                       self?.showInPlaceOfTheKeyboard(panel, in: view, width: width)
                                   }) { [weak self] command in
            self?.ranCommands.append(command)
            self?.onRun?(command)
        }
        // A page of text behind the bar, as the note is behind the keyboard.
        let note = UILabel(frame: CGRect(x: 16, y: 20, width: width - 32, height: 60))
        note.text = "The note's text runs behind the floating bar, as it does behind the keyboard."
        note.numberOfLines = 0
        view.addSubview(note)
        bar.frame = CGRect(x: 0, y: 100, width: width, height: PhoneKeyboardBar.height)
        view.addSubview(bar)
        bar.layoutIfNeeded()
        return bar
    }

    /// The panel below the bar, where the keyboard would be, so the pictures show it.
    private func showInPlaceOfTheKeyboard(_ panel: UIView?, in view: UIView?, width: CGFloat) {
        guard let view else { return }
        for subview in view.subviews where subview is KeyboardPanelsView { subview.removeFromSuperview() }
        guard let panel else { return }
        panel.translatesAutoresizingMaskIntoConstraints = true
        panel.frame = CGRect(x: 0, y: 100 + PhoneKeyboardBar.height, width: width, height: panel.intrinsicContentSize.height)
        view.addSubview(panel)
        panel.layoutIfNeeded()
    }

    private func button(_ label: String, in view: UIView) throws -> UIButton {
        try XCTUnwrap(descendants(of: view, matching: UIButton.self).first { button in button.accessibilityLabel == label }, label)
    }

    /// A key of a panel, visible: the block pad keeps the content it does not show hidden.
    private func key(_ label: String, in view: UIView) throws -> UIButton {
        try XCTUnwrap(descendants(of: view, matching: UIButton.self).first { button in button.accessibilityLabel == label && isShown(button, in: view) }, label)
    }

    private func isShown(_ view: UIView, in container: UIView) -> Bool {
        var current: UIView? = view
        while let candidate = current, candidate !== container {
            if candidate.isHidden { return false }
            current = candidate.superview
        }
        return true
    }

    private func descendants<View: UIView>(of view: UIView, matching type: View.Type) -> [View] {
        view.subviews.flatMap { child in ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }

    private func attachPicture(of view: UIView, named name: String) {
        let picture = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
