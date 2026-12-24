/**
 * File: EditorActions.swift
 * -------------------------
 * Layer: UI
 * Description: What a note's editor asks of the pane around it: pictures, drawings, templates, links, community
 *              plugins, and telling the person of a problem.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import GraphiteCore

/// Actions only the surrounding pane can take for the editor.
struct EditorActions {
    var attach: (() -> Void)?
    var choosePhoto: (() -> Void)?
    /// Nil where the device has no camera.
    var takePhoto: (() -> Void)?
    /// Scans paper pages into a PDF attachment. Nil where the device cannot scan documents.
    var scanDocument: (() -> Void)?
    /// Creates a notebook (a PDF) from the note, embedded or linked at the cursor.
    var newNotebook: (() -> Void)?
    var draw: (() -> Void)?
    /// Whether a base can be inserted (the Bases core plugin is on): the phone's Add menu then offers Base.
    var offersBase = false
    /// Opens the template list for this note; nil while Templates is off.
    var insertTemplate: (() -> Void)?
    /// Starts a new property's name on the note (Add Property… of the Mac's Insert menu, and the row under the note's title
    /// in Live Preview); nil while Properties is off and on the devices whose note has its own control.
    var addProperty: (() -> Void)?
    /// Opens the window's command palette, for the iPhone keyboard bar's Commands button; nil where no palette is offered.
    var openCommandPalette: (() -> Void)?
    /// The vault's palette for the iPhone's Aa panel's text colour, as the editor's Color menu offers it; nil while the
    /// Colors feature is off.
    var textColors: [PaletteColor]?
    /// Adds a colour, as its hex, to the favorite colors of Settings › Colors, from the iPhone's text colour menus
    /// (`TextColorMenu`); nil while the Colors feature is off.
    var addTextColor: ((_ hex: String) -> Void)?
    /// Reads the vault's palette as it is now, for the iPhone's keyboard bar, which lives across changes to the palette:
    /// a colour added from its menu shows in the menu at once. Nil reads `textColors`.
    var readTextColors: (() -> [PaletteColor]?)?
    /// Starts a drawing when Apple Pencil is double-tapped; nil where the note's side is not
    /// focused or the setting is off.
    var drawOnPencilDoubleTap: (() -> Void)?
    /// Changes the vault's font size by pinching (an iPad's and an iPhone's); nil when
    /// Settings › Appearance › Font › Quick Font Size Adjustment is off.
    var quickFontSize: QuickFontSizeAdjustment?
    /// Saves pasted or dropped data as an attachment and embeds it at the range.
    var insertAttachment: ((_ data: Data, _ stem: String, _ fileExtension: String, _ range: NSRange) -> Void)?
    /// Inserts a link to a vault file dragged from the sidebar.
    var insertLinkToVaultFile: ((VaultPath, NSRange) -> Void)?
    /// Tells the person in the window, as the note's own pane may be gone (`PasteDestination`).
    var reportProblem: ((any Error) -> Void)?
    /// Called when the note starts taking typing, so its side of the split is focused.
    var beginEditing: (() -> Void)?
    /// Called for each change made in the editor of the window in use, where a note can go on taking typing without starting to
    /// again: beside another window on an iPad, and on the Mac after a right-click in a window behind.
    var textDidChange: (() -> Void)?
    /// Follows a link in a new tab (⌘-tap) or on the other side of the split (⌥⌘-tap).
    var followLinkElsewhere: ((_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void)?
    /// The window's wording for the side of its split the note is not on, for a link's menu.
    var otherSideTitle: () -> String = { "Open to the Right" }
    /// Tells community plugins the note changed or the cursor moved, as Obsidian's editor
    /// does; returns the change's revision when plugins suggest as the person types, so the
    /// suggestions list can ask for theirs. Nil while no plugin listens.
    var pluginEditorDidChange: (() -> Int?)?
    /// Offers a paste (its text and HTML) to community plugins that listen; true when one took
    /// it over. Nil while no plugin listens.
    var pluginPaste: ((_ text: String?, _ html: String?) async -> Bool)?
    /// Offers a drop (the files' names and types, or text) to plugins that listen.
    var pluginDrop: ((_ files: [(name: String, type: String)], _ text: String?) async -> Bool)?
    /// The entries a `/` lists in the note; nil while Slash Commands is off. The editor keeps
    /// it with the other actions, and the note's suggestions hold it weakly: its entries act
    /// through the pane, which holds the note.
    var slashCommands: SlashCommandSource?
    /// The vault's math snippets, asked at each key; nil while Math Snippets is off, so typing asks nothing.
    var mathSnippets: MathSnippetLibrary?
    #if canImport(UIKit)
    /// Community plugins' items for the editor's menu at the cursor; nil while no plugin adds any.
    var pluginEditMenuElement: (() -> UIMenuElement)?
    #elseif canImport(AppKit)
    /// Community plugins' items for the editor's context menu at the cursor, which the Mac
    /// asks for before it opens the menu; nil while no plugin adds any.
    var pluginContextMenuItems: (() async -> [NSMenuItem])?
    #endif
}
