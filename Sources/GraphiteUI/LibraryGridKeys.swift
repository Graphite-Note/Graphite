/**
 * File: LibraryGridKeys.swift
 * ---------------------------
 * Layer: UI
 * Description: The library's grid with a keyboard, as the Finder's icon view: the arrow keys move the highlight
 *              (⇧ extends it), ⌘A chooses every tile, Return renames, ⌘↓ opens, ⌘↑ goes to the enclosing folder,
 *              Escape clears the highlight, and typing the start of a name highlights the first item it begins. The File menu's ⌘⌫ and ⌘D act on
 *              the highlight, which the grid gives the File menu while it has the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore
#if os(macOS)
import AppKit
#endif

/// Where an arrow key takes the highlight among the grid's tiles, as the Finder's icon view moves it. Pure values.
struct LibraryGridMove {
    enum Direction: Equatable {
        case left, right, up, down
    }

    /// The tile reached from `index` (nil when nothing is highlighted) among `count` tiles laid out in `columnCount`
    /// columns. With nothing highlighted any arrow reaches the first tile; at an edge the highlight stays; down from a
    /// row whose next row is shorter reaches the last tile.
    static func target(from index: Int?, direction: Direction, count: Int, columnCount: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let index, index < count else { return 0 }
        let columns = max(columnCount, 1)
        switch direction {
        case .left: return max(index - 1, 0)
        case .right: return min(index + 1, count - 1)
        case .up: return index - columns >= 0 ? index - columns : index
        case .down:
            if index + columns < count { return index + columns }
            // A shorter last row: the Finder goes to its last tile, unless the highlight is already in the last row.
            return index / columns < (count - 1) / columns ? count - 1 : index
        }
    }

    /// How many columns an adaptive grid lays out in `width`, as `LazyVGrid` fits them.
    static func columnCount(width: CGFloat, padding: CGFloat, minimumColumnWidth: CGFloat, spacing: CGFloat) -> Int {
        DisplayFoldLayout.columnCount(availableWidthPoints: width - 2 * padding, minimumColumnWidthPoints: minimumColumnWidth,
                                      spacingPoints: spacing, isDividedByFold: false)
    }
}

/// The letters typed in a row to find an item by its name, forgotten after a pause, as the Finder's type-select.
struct LibraryTypeSelect {
    private(set) var typedText = ""
    private var lastKeyTime: Date?

    /// A pause this long starts a new name.
    static let pauseSeconds: TimeInterval = 1

    /// Adds `characters` typed at `time` and returns the text typed so far.
    mutating func type(_ characters: String, at time: Date) -> String {
        if let lastKeyTime, time.timeIntervalSince(lastKeyTime) > Self.pauseSeconds { typedText = "" }
        typedText += characters
        lastKeyTime = time
        return typedText
    }

    /// The first of `names` that begins with `typedText`, ignoring case and accents.
    static func match(_ typedText: String, in names: [String]) -> Int? {
        guard !typedText.isEmpty else { return nil }
        return names.firstIndex { name in
            name.range(of: typedText, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

#if os(macOS)
/// What the Mac's keyboard reads of the library and asks of it.
struct LibraryGridKeyboardInputs {
    let library: LibraryModel
    let entries: LibraryEntryPresentation
    let actions: LibraryActions
    let naming: LibraryTileNaming
    /// A column's least width and the grid's padding and spacing, from which the arrow keys count a row's tiles.
    let tileWidth: CGFloat
    let gridPadding: CGFloat
    let columnSpacing: CGFloat
    /// Raised by each click on a tile and by the end of a rename, each of which gives the grid the keyboard.
    let clickCount: Int
    let open: (VaultEntry) -> Void
}

extension EventModifiers {
    /// The modifier keys held down. A key press also tells that Caps Lock is on and that the key is one of the number pad:
    /// neither makes Return or a typed letter another key.
    var heldModifierKeys: EventModifiers { intersection([.command, .option, .control, .shift]) }
}

/// The library's grid with the keyboard, as the Finder's icon view. The grid takes the keyboard when the library shows, when
/// a tile is clicked and when another folder shows, so the keys work as soon as the Finder's would. While it has the
/// keyboard it hands its highlight to the File menu (`LibraryActions.showKeyboardSelection`), and the library renames in
/// place for File › Rename… and a tile's Rename… (`LibraryTileNaming`).
struct LibraryGridKeyboard: ViewModifier {
    @Binding var selection: LibrarySelection
    let inputs: LibraryGridKeyboardInputs
    @State private var width: CGFloat = 0
    @State private var typedName = LibraryTypeSelect()
    @State private var hasKeyboard = false
    @FocusState private var isFocused: Bool

    private var library: LibraryModel { inputs.library }
    private var orderedPaths: [VaultPath] { library.items.map(\.path) }

    /// What the File menu's file commands act on: the highlighted tiles while the grid has the keyboard.
    private var keyboardSelection: [VaultEntry] {
        hasKeyboard ? library.items.filter { entry in selection.isChosen(entry.path) } : []
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { newWidth in width = newWidth }
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            // Asked for once the views of the request are in the window: a folder's new tiles took the focus asked for
            // as they appeared.
            .task(id: "\(inputs.clickCount)|\(library.folder.rawValue)") {
                await Task.yield()
                isFocused = true
            }
            .onChange(of: isFocused) { _, focused in hasKeyboard = focused }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return, .escape]) { press in handle(press) }
            .onKeyPress(phases: .down) { press in findByName(press) }
            // Edit › Select All and ⌘A, which reach the grid only while it has the keyboard: a field keeps them for its text.
            .onCommand(#selector(NSResponder.selectAll(_:))) { selection.selectAll(of: orderedPaths) }
            // Select in the View Options menu leaves the keyboard where it was; Escape then ends the choice from the grid.
            .onChange(of: selection.isSelecting) { _, isSelecting in if isSelecting { isFocused = true } }
            .onChange(of: keyboardSelection, initial: true) { _, entries in inputs.actions.showKeyboardSelection(entries) }
            .onAppear {
                inputs.naming.listedPaths = { [library] in library.items.map(\.path) }
                inputs.actions.attachNaming(inputs.naming)
            }
            .onDisappear {
                inputs.actions.showKeyboardSelection([])
                inputs.actions.detachNaming(inputs.naming)
            }
    }

    /// While a tile's name is edited every key is the field's.
    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard inputs.naming.renamingPath == nil else { return .ignored }
        let command = press.modifiers.contains(.command), shift = press.modifiers.contains(.shift)
        switch press.key {
        case .upArrow where command: showEnclosingFolder()
        case .downArrow where command: openHighlighted()
        case .leftArrow: move(.left, extending: shift)
        case .rightArrow: move(.right, extending: shift)
        case .upArrow: move(.up, extending: shift)
        case .downArrow: move(.down, extending: shift)
        case .return where press.modifiers.heldModifierKeys.isEmpty:
            if let path = selection.onlyChosenPath(in: orderedPaths) { inputs.naming.renamingPath = path }
        case .escape: if selection.isSelecting { selection.end() } else { selection.deselectAll() }
        default: return .ignored
        }
        return .handled
    }

    private func move(_ direction: LibraryGridMove.Direction, extending: Bool) {
        let columnCount = LibraryGridMove.columnCount(width: width, padding: inputs.gridPadding, minimumColumnWidth: inputs.tileWidth,
                                                      spacing: inputs.columnSpacing)
        selection.move(direction, extending: extending, among: orderedPaths, columnCount: columnCount)
    }

    private func openHighlighted() {
        guard let path = selection.focusPath, selection.isChosen(path),
              let entry = library.items.first(where: { entry in entry.path == path }) else { return }
        inputs.open(entry)
    }

    private func showEnclosingFolder() {
        guard !library.folder.rawValue.isEmpty else { return }
        Task { await library.show(library.folder.parent) }
    }

    /// Letters, digits and spaces with no modifier but ⇧ find a name; everything else is left to the menus.
    private func findByName(_ press: KeyPress) -> KeyPress.Result {
        guard inputs.naming.renamingPath == nil, press.modifiers.heldModifierKeys.subtracting(.shift).isEmpty, !press.characters.isEmpty,
              press.characters.unicodeScalars.allSatisfy({ scalar in
                  CharacterSet.alphanumerics.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar) || scalar == " "
              })
        else { return .ignored }
        let typedText = typedName.type(press.characters, at: .now)
        let names = library.items.map { entry in inputs.entries.displayName(entry.path) }
        guard let position = LibraryTypeSelect.match(typedText, in: names) else { return .handled }
        selection.apply(.replace, to: orderedPaths[position], among: orderedPaths)
        return .handled
    }
}
#endif
