/**
 * File: EditorContextMenu.swift
 * -----------------------------
 * Layer: UI
 * Description: The editor's context menu, the Format and Insert menus of the toolbar and the Mac menu bar, and the
 *              entries the slash commands list, drawn from the same entries.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// What the note editor's context menu (the Mac's right-click menu, the iPad's edit menu)
/// asks of the pane that shows the note. Every edit goes through the pane's session, as the
/// toolbar's Format menu does, so undo and the selection afterwards behave the same.
struct EditorContextMenuActions {
    /// Runs a toolbar command on the note.
    let run: (EditorCommand) -> Void
    /// The note's text and selection as they are when asked: when a menu opens, and again when
    /// an item is chosen.
    let noteState: () -> (text: NSString, selection: NSRange)
    /// Applies an edit computed on `noteState`, so it can be undone.
    let apply: (MarkdownTextEdit) -> Void
    /// Inserts a block on lines of its own, after the selection, which stays in the note.
    let insertBlock: (String) -> Void
    /// The vault's palette; nil while the Colors feature is off, which has no Color menu.
    let colors: [PaletteColor]?
    /// Wraps the selection, or the word at the cursor, in Obsidian's Colors syntax `~={hex}text=~`; the placeholder
    /// stands in for the text when there is neither.
    let insertColor: (_ hexColor: String, _ placeholder: String) -> Void
    /// Opens the picker for a link to a note.
    let linkToNote: () -> Void
    /// Opens the template picker; nil while templates are unavailable.
    let template: (() -> Void)?
    /// Whether Insert lists Base: while the Bases feature is off a base block would only show its YAML.
    var offersBase = true
    /// Opens the system colour picker on the text's colour, and colours the selection, or the word at the cursor, in the
    /// colour chosen; nil where no picker can open.
    var pickOtherColor: (() -> Void)?
    /// Adds a colour the text has to the favorite colors of Settings › Colors; nil where they cannot change from here.
    var addToFavorites: ((_ hex: String) -> Void)?
    /// Opens the icon picker for the icon above the note's title; nil while the note's look is off or in the reading view.
    var addIcon: (() -> Void)?
    /// Opens a picture picker for the cover above the note's title; nil as `addIcon` is.
    var addCover: ((NoteCoverSource) -> Void)?
    /// Opens the list of the vault's bases and their views, whose choice writes an embed of it into the note (Insert › Base…).
    var chooseBaseEmbed: (() -> Void)?
    /// Leaves a table's cell being edited for the line below its table, before an entry the pane runs itself (Photos, Files,
    /// Add Property) reads the note's cursor; nil for the menus of the note's own text.
    var leaveEditedTableCell: (() -> Void)?

    func runInPane(_ paneAction: () -> Void) {
        leaveEditedTableCell?()
        paneAction()
    }
}

/// One entry of the editor's context menu, described apart from the platform's menu classes
/// so the Mac and the iPad show the same items.
struct EditorContextMenuEntry {
    enum Content {
        case action(isEnabled: Bool, perform: @MainActor () -> Void)
        case submenu([EditorContextMenuEntry])
        /// Entries set apart from their neighbors by a separator (a Mac menu) or an inline
        /// section (an iPad menu).
        case group([EditorContextMenuEntry])
    }

    let title: String
    let systemImage: String?
    let content: Content
    /// The hex of a color entry, drawn as a swatch before its name, as the Aa panel's color menu draws it (`TextColorMenu`).
    var swatchHex: String?
    /// The colour of a highlight colour entry, drawn as a swatch before its name as `swatchHex` is.
    var highlightSwatch: HighlightColor?
    /// The title where the entry is listed apart from its submenu, as a `/` lists it; nil where `title` says enough by itself.
    var titleOutsideSubmenu: String?
    /// Another name a `/` finds the entry under, as people know it from elsewhere; never shown.
    var otherName: String?

    static func action(_ title: String, _ systemImage: String? = nil, isEnabled: Bool = true,
                       perform: @escaping @MainActor () -> Void) -> EditorContextMenuEntry {
        EditorContextMenuEntry(title: title, systemImage: systemImage, content: .action(isEnabled: isEnabled, perform: perform))
    }

    /// A color of the palette: its name in title case with its swatch, which `insertColor` colors the text with.
    static func color(_ color: PaletteColor, perform: @escaping @MainActor () -> Void) -> EditorContextMenuEntry {
        EditorContextMenuEntry(title: color.displayName, systemImage: nil, content: .action(isEnabled: true, perform: perform), swatchHex: color.hex)
    }

    /// A highlight colour with its swatch.
    static func highlightColor(_ color: HighlightColor, perform: @escaping @MainActor () -> Void) -> EditorContextMenuEntry {
        EditorContextMenuEntry(title: color.title, systemImage: nil, content: .action(isEnabled: true, perform: perform), highlightSwatch: color)
    }

    static func submenu(_ title: String, _ systemImage: String, _ entries: [EditorContextMenuEntry]) -> EditorContextMenuEntry {
        EditorContextMenuEntry(title: title, systemImage: systemImage, content: .submenu(entries))
    }

    static func group(_ entries: [EditorContextMenuEntry]) -> EditorContextMenuEntry {
        EditorContextMenuEntry(title: "", systemImage: nil, content: .group(entries))
    }
}

/// The items of Obsidian's editor context menu that Graphite offers, in Obsidian's order:
/// links, then the Color, Format, Paragraph and Insert submenus. The toolbar's and the Mac menu bar's
/// Format and Insert menus are made from the same entries (`formatMenuEntries`, `insertMenuEntries`),
/// so the three never differ. The entries are built when a menu opens, never while typing.
///
/// Left out, because Graphite has no working command for them: Search for the selection and
/// Format › Clear Formatting. Color ends with Other Color…, the system colour picker for any colour (the colour panel on the
/// Mac, which reports a colour when the pointer lets go, so each choice is one edit), as the iPhone's Aa panel does, and,
/// in the context menu, Add to Favorites for a colour the text has that the list has not.
@MainActor
enum EditorContextMenuContent {
    /// The blocks the toolbar's Format menu and this menu insert.
    nonisolated static let tableBlock = "| Column | Column |\n| --- | --- |\n|  |  |"
    nonisolated static let mathBlock = "$$\n\n$$"
    nonisolated static let calloutBlock = "> [!note]\n> "
    nonisolated static let codeBlock = "```\n\n```"
    static let mermaidBlock = "```mermaid\n\n```"
    /// A base inside the note, as Obsidian's Insert new base writes it: a table of every note, whose YAML is the same as a `.base` file's.
    nonisolated static let baseBlock = "```base\nviews:\n  - type: table\n    name: Table\n```"
    nonisolated static let horizontalRule = "---"
    /// A rule on a note's first line: `---` there opens the note's properties.
    nonisolated static let horizontalRuleStartingANote = "***"
    /// An embed on a line of its own, its target to type between the brackets, where the
    /// link suggestions list the vault's files.
    nonisolated static let embedBlock = "![[]]"

    /// Where the cursor goes in a block just inserted, as a range of `block`: the part to
    /// fill in. Nil for a block with nothing to fill in, such as a rule.
    nonisolated static func typingPlace(inBlock block: String) -> NSRange? {
        let text = block as NSString
        switch block {
        case tableBlock: return text.range(of: "Column")
        case mathBlock, codeBlock, mermaidBlock: return NSRange(location: text.range(of: "\n").location + 1, length: 0)
        case calloutBlock: return NSRange(location: text.length, length: 0)
        case embedBlock: return NSRange(location: text.range(of: "]]").location, length: 0)
        default: return nil
        }
    }

    static func entries(actions: EditorContextMenuActions, editorActions: EditorActions) -> [EditorContextMenuEntry] {
        var submenus: [EditorContextMenuEntry] = []
        if let colors = actions.colors { submenus.append(colorMenu(colors: colors, actions: actions, checksColorRemoval: true)) }
        submenus.append(highlightColorMenu(actions: actions, checksHighlight: true))
        submenus.append(.submenu("Format", "textformat", formatEntries(actions: actions)))
        submenus.append(paragraphMenu(actions: actions))
        submenus.append(.submenu("Insert", "paperclip", insertEntries(actions: actions, editorActions: editorActions)))
        // On a link, the Mac opens and copies it instead of adding one (`linkEntries`).
        #if os(macOS)
        let linkEntries = linkEntries(actions: actions, editorActions: editorActions)
        #else
        let linkEntries: [EditorContextMenuEntry] = []
        #endif
        let links: [EditorContextMenuEntry] = linkEntries.isEmpty ? [
            .action("Add Link", "link") { actions.run(.insertWikilink) },
            .action("Add External Link", "link.badge.plus") { actions.run(.insertMarkdownLink) },
        ] : linkEntries
        return webAddressEntries(actions: actions) + [.group(links), .group(submenus)]
    }

    /// On a bare web address: Use Page Title writes `[title](address)`, and on a YouTube
    /// address Show Preview writes `![title](address)` on a line of its own, drawn as a card.
    /// The page is fetched only when one is chosen; a title that cannot be fetched writes no
    /// link, and a preview is written without its title.
    private static func webAddressEntries(actions: EditorContextMenuActions) -> [EditorContextMenuEntry] {
        let noteState = actions.noteState()
        guard let address = WebLinkEditing.bareAddress(at: noteState.selection.location, in: noteState.text) else { return [] }
        var entries: [EditorContextMenuEntry] = [
            .action("Use Page Title", "textformat") {
                applyingAfterFetching(address, actions) { details, text in
                    details?.title.flatMap { title in WebLinkEditing.titledLink(address, title: title, in: text) }
                }
            },
        ]
        if WebLinkEditing.offersPreview(of: address, in: noteState.text) {
            entries.append(.action("Show Preview", "play.rectangle") {
                applyingAfterFetching(address, actions) { details, text in WebLinkEditing.preview(address, title: details?.title ?? "", in: text) }
            })
        }
        return [.group(entries)]
    }

    /// The Format menu of the menu bar and the toolbar: the Format submenu's items, then the Color
    /// and Paragraph submenus. Built while a view is built, so it never reads the note: Color's
    /// Remove, which is dimmed when the selection has no color, is left to the context menu.
    static func formatMenuEntries(actions: EditorContextMenuActions) -> [EditorContextMenuEntry] {
        var submenus: [EditorContextMenuEntry] = []
        if let colors = actions.colors { submenus.append(colorMenu(colors: colors, actions: actions, checksColorRemoval: false)) }
        submenus.append(highlightColorMenu(actions: actions, checksHighlight: false))
        submenus.append(paragraphMenu(actions: actions))
        return formatEntries(actions: actions) + [.group(submenus)]
    }

    /// The Insert menu of the menu bar and the toolbar, with the items of the Insert submenu.
    static func insertMenuEntries(actions: EditorContextMenuActions, editorActions: EditorActions) -> [EditorContextMenuEntry] {
        insertEntries(actions: actions, editorActions: editorActions)
    }

    /// What a `/` lists from the note's menus (`SlashCommandList`): the Paragraph entries, then
    /// Insert's, then Format's, so the blocks come first as in Notion. Like the menus, they are
    /// built when the list opens, never while typing.
    static func slashMenuEntries(actions: EditorContextMenuActions, editorActions: EditorActions) -> [EditorContextMenuEntry] {
        [paragraphMenu(actions: actions)] + insertEntries(actions: actions, editorActions: editorActions) + formatEntries(actions: actions)
    }

    /// - Parameter checksColorRemoval: Whether Remove is dimmed when the selection has no color, which reads the note.
    private static func colorMenu(colors: [PaletteColor], actions: EditorContextMenuActions, checksColorRemoval: Bool) -> EditorContextMenuEntry {
        let paletteHexByName = Dictionary(colors.map { color in (color.name, color.hex) }, uniquingKeysWith: { firstHex, _ in firstHex })
        let colorEntries: [EditorContextMenuEntry] = colors.map { color in
            .color(color) { actions.insertColor(color.hex, color.name) }
        }
        var choiceEntries: [EditorContextMenuEntry] = []
        if let pickOtherColor = actions.pickOtherColor {
            choiceEntries.append(.action("Other Color…", "paintpalette") { pickOtherColor() })
        }
        guard checksColorRemoval else {
            return .submenu("Color", "paintpalette", choiceEntries.isEmpty ? colorEntries : [.group(colorEntries), .group(choiceEntries)])
        }
        let noteState = actions.noteState()
        if let addToFavorites = actions.addToFavorites,
           let appliedHex = TextColorEditing.colorHex(ofLinesAround: noteState.selection, in: noteState.text, paletteHexByName: paletteHexByName),
           FavoriteColorEditing.offersKeeping(hex: appliedHex, in: colors) {
            choiceEntries.append(EditorContextMenuEntry(title: "Add to Favorites", systemImage: nil,
                                                        content: .action(isEnabled: true) { addToFavorites(appliedHex) }, swatchHex: appliedHex))
        }
        // The Colors syntax's colour first, else an HTML span's (`HTMLColorSpans`).
        func removal(in text: NSString, selection: NSRange) -> MarkdownTextEdit? {
            TextColorMarkup.removingColor(in: text, selection: selection, paletteHexByName: paletteHexByName)
                ?? HTMLColorSpans.removingColor(in: text, selection: selection)
        }
        let canRemoveColor = removal(in: noteState.text, selection: noteState.selection) != nil
        let removeEntry = EditorContextMenuEntry.action("Remove", "xmark.circle", isEnabled: canRemoveColor) {
            applying(actions) { text, selection in removal(in: text, selection: selection) }
        }
        let groups: [EditorContextMenuEntry] = [.group(colorEntries)] + (choiceEntries.isEmpty ? [] : [.group(choiceEntries)]) + [.group([removeEntry])]
        return .submenu("Color", "paintpalette", groups)
    }

    /// Highlight Color: the theme's own highlight colour (Default) and the six colours of `HighlightColor`, which
    /// highlight the selection or the word, or recolour the highlight the cursor is in; in the context menu also Remove
    /// Highlight, faded outside a highlight.
    /// - Parameter checksHighlight: Whether Remove Highlight is offered, which reads the note.
    private static func highlightColorMenu(actions: EditorContextMenuActions, checksHighlight: Bool) -> EditorContextMenuEntry {
        let colorEntries: [EditorContextMenuEntry] = [.action("Default", "highlighter") { actions.run(.highlightColor(nil)) }]
            + HighlightColor.allCases.map { color in .highlightColor(color) { actions.run(.highlightColor(color)) } }
        guard checksHighlight else { return .submenu(highlightColorTitle, "highlighter", colorEntries) }
        let noteState = actions.noteState()
        let isInHighlight = HighlightColorEditing.highlight(around: noteState.selection, in: noteState.text) != nil
        let removeEntry = EditorContextMenuEntry.action("Remove Highlight", "xmark.circle", isEnabled: isInHighlight) {
            // Not the Highlight command, which would highlight the other pieces of a selection of several.
            applying(actions) { text, selection in MarkdownEditing.togglingWrap("==", in: text, selection: selection) }
        }
        return .submenu(highlightColorTitle, "highlighter", [.group(colorEntries), .group([removeEntry])])
    }

    /// The highlight colours' submenu's title, which the iPhone's edit menu finds it by.
    static let highlightColorTitle = "Highlight Color"

    private static func formatEntries(actions: EditorContextMenuActions) -> [EditorContextMenuEntry] {
        [
            .action("Bold", "bold") { actions.run(.bold) },
            .action("Italic", "italic") { actions.run(.italic) },
            .action("Strikethrough", "strikethrough") { actions.run(.strikethrough) },
            .action("Highlight", "highlighter") { actions.run(.highlight) },
            .action("Code", "chevron.left.forwardslash.chevron.right") { actions.run(.code) },
            .action("Inline Math", "function") { actions.run(.math) },
            .action("Comment", "eye.slash") { actions.run(.comment) },
        ]
    }

    private static func paragraphMenu(actions: EditorContextMenuActions) -> EditorContextMenuEntry {
        var headingEntries: [EditorContextMenuEntry] = (1...6).map { level in
            .action("Heading \(level)") { actions.run(.heading(level)) }
        }
        headingEntries.append(.action("Body", "text.alignleft") { applying(actions, ParagraphEditing.removingHeadingMarks) })
        return .submenu("Paragraph", "paragraph", [
            .group([
                .action("Bulleted List", "list.bullet") { actions.run(.bulletList) },
                .action("Numbered List", "list.number") { actions.run(.numberedList) },
                .action("Task", "checklist") { actions.run(.task) },
            ]),
            .group(headingEntries),
            .group([
                .action("Quote", "text.quote") { applying(actions, ParagraphEditing.togglingQuote) },
            ]),
        ])
    }

    private static func insertEntries(actions: EditorContextMenuActions, editorActions: EditorActions) -> [EditorContextMenuEntry] {
        let blockEntries: [EditorContextMenuEntry] = [
            .action(NoteAddMenuEntry.table.insertMenuTitle, "tablecells") { actions.insertBlock(tableBlock) },
            .action("Callout", "text.bubble") { actions.insertBlock(calloutBlock) },
            .action("Code Block", "curlybraces") { actions.insertBlock(codeBlock) },
            .action("Math Block", "function") { actions.insertBlock(mathBlock) },
            .action("Mermaid Diagram", "flowchart") { actions.insertBlock(mermaidBlock) },
            .action("Horizontal Rule", "minus") { actions.insertBlock(horizontalRule) },
            .action("Tag", "number") { actions.run(.insertTag) },
        ]
        + (actions.offersBase
           ? [EditorContextMenuEntry.action(NoteAddMenuEntry.base.insertMenuTitle, "tablecells.badge.ellipsis") { actions.chooseBaseEmbed?() },
              EditorContextMenuEntry.action(NoteAddMenuEntry.newInlineBaseTitle, "rectangle.badge.plus") { actions.insertBlock(baseBlock) }] : [])
        var attachmentEntries: [EditorContextMenuEntry] = [
            .action(NoteAddMenuEntry.linkToNote.insertMenuTitle, "link") { actions.linkToNote() },
            .action("Embed", "rectangle.on.rectangle") { actions.insertBlock(embedBlock) },
        ]
        if let choosePhoto = editorActions.choosePhoto {
            attachmentEntries.append(.action(NoteAddMenuEntry.photos.insertMenuTitle, "photo.on.rectangle") { actions.runInPane(choosePhoto) })
        }
        if let takePhoto = editorActions.takePhoto {
            attachmentEntries.append(.action(NoteAddMenuEntry.takePhoto.insertMenuTitle, "camera") { actions.runInPane(takePhoto) })
        }
        if let scanDocument = editorActions.scanDocument {
            attachmentEntries.append(.action(NoteAddMenuEntry.scanDocument.insertMenuTitle, "doc.viewfinder") { actions.runInPane(scanDocument) })
        }
        if let attach = editorActions.attach {
            attachmentEntries.append(.action(NoteAddMenuEntry.files.insertMenuTitle, "doc.badge.plus") { actions.runInPane(attach) })
        }
        if let notebook = editorActions.newNotebook { attachmentEntries.append(.action("New Notebook…", "book.closed") { actions.runInPane(notebook) }) }
        if let draw = editorActions.draw {
            attachmentEntries.append(.action(NoteAddMenuEntry.drawing.insertMenuTitle, "pencil.tip.crop.circle.badge.plus") { actions.runInPane(draw) })
        }
        if let template = actions.template { attachmentEntries.append(.action("Template…", "doc.on.doc") { template() }) }
        if let addProperty = editorActions.addProperty {
            attachmentEntries.append(.action("Add Property…", "list.bullet.rectangle") { actions.runInPane(addProperty) })
        }
        return [.group(blockEntries), .group(attachmentEntries)] + pageLookEntries(actions: actions)
    }

    /// Fetches the address's page, then computes an edit on the note as it is when the page
    /// answers, and applies it; nothing when the edit cannot be made.
    private static func applyingAfterFetching(_ address: BareWebAddress, _ actions: EditorContextMenuActions,
                                              makeEdit: @escaping (WebLinkDetails?, NSString) -> MarkdownTextEdit?) {
        Task {
            let details = await WebLinkDetailsFetching.details(for: address.location)
            applying(actions) { text, _ in makeEdit(details, text) }
        }
    }

    /// Computes an edit on the note as it is when the item is chosen, and applies it.
    private static func applying(_ actions: EditorContextMenuActions, _ makeEdit: (_ text: NSString, _ selection: NSRange) -> MarkdownTextEdit?) {
        let noteState = actions.noteState()
        guard let edit = makeEdit(noteState.text, noteState.selection) else { return }
        actions.apply(edit)
    }
}

#if canImport(UIKit)
extension EditorContextMenuContent {
    /// The entries as the edit menu shows them: submenus open a second level, and groups
    /// are sections.
    @MainActor
    static func menuElements(actions: EditorContextMenuActions, editorActions: EditorActions) -> [UIMenuElement] {
        entries(actions: actions, editorActions: editorActions).map { entry in entry.menuElement() }
    }
}

extension EditorContextMenuEntry {
    @MainActor
    func menuElement() -> UIMenuElement {
        let image = highlightSwatch?.swatchImage ?? swatchHex.flatMap(ColorSwatch.uiImage(hex:)) ?? systemImage.flatMap { name in UIImage(systemName: name) }
        switch content {
        case .action(let isEnabled, let perform):
            return UIAction(title: title, image: image, attributes: isEnabled ? [] : .disabled) { _ in perform() }
        case .submenu(let entries):
            return UIMenu(title: title, image: image, children: entries.map { entry in entry.menuElement() })
        case .group(let entries):
            return UIMenu(title: "", options: .displayInline, children: entries.map { entry in entry.menuElement() })
        }
    }
}
#elseif canImport(AppKit)
/// A menu item that runs a closure. A menu item holds its target weakly, so it is its own.
private final class EditorContextMenuActionItem: NSMenuItem, NSMenuItemValidation {
    private let perform: @MainActor () -> Void
    /// Kept apart from `isEnabled`: a menu that enables its items automatically asks the
    /// target, and would otherwise enable every item.
    private let isActionEnabled: Bool

    init(title: String, isEnabled: Bool, perform: @escaping @MainActor () -> Void) {
        self.perform = perform
        isActionEnabled = isEnabled
        super.init(title: title, action: #selector(EditorContextMenuActionItem.performAction), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        perform = {}
        isActionEnabled = false
        super.init(coder: coder)
    }

    @MainActor @objc private func performAction() { perform() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { isActionEnabled }
}

extension NSMenu {
    /// Puts Graphite's items first in the editor's context menu, with a separator before the
    /// system's items as in Obsidian, and takes out the system's Font submenu: it changes the
    /// font of text that is plain Markdown, which does nothing useful.
    func insertEditorContextMenuEntries(_ entries: [EditorContextMenuEntry]) {
        removeFontSubmenu()
        let editorItems = Self.menuItems(for: entries)
        guard !editorItems.isEmpty else { return }
        for (position, item) in editorItems.enumerated() { insertItem(item, at: position) }
        insertItem(.separator(), at: editorItems.count)
    }

    /// The Font submenu is the one with the font panel (or boldface or underline) in it, found
    /// by its actions because its title is translated. Left alone when not found.
    private func removeFontSubmenu() {
        let fontActions = ["orderFrontFontPanel:", "toggleBoldface:", "underline:"].map { name in NSSelectorFromString(name) }
        for item in items {
            guard let submenu = item.submenu,
                  submenu.items.contains(where: { subitem in subitem.action.map { action in fontActions.contains(action) } ?? false }) else { continue }
            removeItem(item)
        }
    }

    static func menuItems(for entries: [EditorContextMenuEntry]) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for entry in entries {
            if case .group(let groupEntries) = entry.content {
                let groupItems = menuItems(for: groupEntries)
                guard !groupItems.isEmpty else { continue }
                if !items.isEmpty { items.append(.separator()) }
                items.append(contentsOf: groupItems)
                continue
            }
            items.append(menuItem(for: entry))
        }
        return items
    }

    private static func menuItem(for entry: EditorContextMenuEntry) -> NSMenuItem {
        let item: NSMenuItem
        switch entry.content {
        case .action(let isEnabled, let perform):
            item = EditorContextMenuActionItem(title: entry.title, isEnabled: isEnabled, perform: perform)
        case .submenu(let entries):
            item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: entry.title)
            for childItem in menuItems(for: entries) { submenu.addItem(childItem) }
            item.submenu = submenu
        case .group:
            // Groups are flattened by `menuItems(for:)`; one never reaches here.
            item = NSMenuItem()
        }
        if let systemImage = entry.systemImage { item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: entry.title) }
        if let swatchHex = entry.swatchHex { item.image = ColorSwatch.nsImage(hex: swatchHex) }
        if let highlightSwatch = entry.highlightSwatch { item.image = highlightSwatch.swatchImage }
        return item
    }
}
#endif
