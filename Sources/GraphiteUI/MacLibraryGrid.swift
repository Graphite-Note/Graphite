/**
 * File: MacLibraryGrid.swift
 * --------------------------
 * Layer: UI
 * Description: The library's grid on the Mac in SwiftUI's library: what the library hands it, and the scroll view that
 *              shows its tiles (`MacLibraryGridView`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// What the grid shows and asks, given again whenever the library draws.
struct MacLibraryGridInputs {
    let library: LibraryModel
    let folder: VaultPath
    let entries: LibraryEntryPresentation
    /// The folder's files and folders in the order shown.
    let items: [VaultEntry]
    let sortOrder: FileSortOrder
    let selection: LibrarySelection
    /// The least width of a column, at the text size.
    let minimumTileWidth: CGFloat
    /// How much larger than at the default text size the words and pictures are.
    let textScale: CGFloat
    var nameLineLimit = MacLibraryTileMetrics.nameLineLimit
    /// The accent color on a note's page, which is light also in a dark window; nil for the grid's own.
    var pageAccentColor: Color.Resolved?
    /// The tile whose name is a field, and the field.
    let renaming: (path: VaultPath, field: LibraryTileRenaming)?
    let actions: MacLibraryGridActions
    var noteIcons: NoteIconCatalog?
    /// Whether the first tile of a row is at its right, as in a language written from right to left.
    var isRightToLeft = false
    /// The side the vault's notes are laid out from, and so the pages of their tiles.
    var vaultSide = LayoutDirection.leftToRight
    var menuSurroundings = VaultEntryMenuSurroundings()
}

/// What the grid asks of the library.
struct MacLibraryGridActions {
    let open: (VaultEntry) -> Void
    /// A click that chooses a tile; outside choosing several a plain one highlights it alone.
    let choose: (VaultEntry, LibrarySelection.Gesture) -> Void
    /// Opens Finder's folder popover over a tile, whose frame is in the grid's visible area.
    let customizeFolder: (VaultEntry, _ tileFrame: CGRect) -> Void
    /// The menu of a tile that is one of several chosen, for all of them; nil for a tile with a menu of its own.
    let chosenItemsMenu: (VaultEntry) -> [VaultEntryMenuItem]?
    /// What a right-click beside the tiles offers.
    let creationMenu: () -> [VaultEntryMenuItem]
    let drops: LibraryDropActions
    /// Told while a drag is held over the grid's own folder, outside its folder tiles.
    let setDropTargeted: (Bool) -> Void
}

/// The grid as a view of the library. Its tiles are reused, so a row that scrolls on screen fills views that are there
/// already: SwiftUI's lazy grid made each tile anew, some 15 ms of the main thread for one.
struct MacLibraryGrid: NSViewRepresentable {
    let inputs: MacLibraryGridInputs
    let dropping: MacLibraryGridDropping

    func makeNSView(context: Context) -> MacLibraryGridScrollView {
        let scrollView = MacLibraryGridScrollView()
        dropping.grid = scrollView.gridView
        return scrollView
    }

    func updateNSView(_ scrollView: MacLibraryGridScrollView, context: Context) {
        let environment = context.environment
        var inputs = inputs
        inputs.noteIcons = environment.noteIcons
        inputs.isRightToLeft = environment.layoutDirection == .rightToLeft
        inputs.vaultSide = environment.vaultSide
        if environment.dynamicTypeSize.isAccessibilitySize { inputs.nameLineLimit = MacLibraryTileMetrics.accessibilityNameLineLimit }
        inputs.menuSurroundings = VaultEntryMenuSurroundings(environment)
        var pageEnvironment = environment
        pageEnvironment.colorScheme = .light
        inputs.pageAccentColor = Color.accentColor.resolve(in: pageEnvironment)
        scrollView.gridView.show(inputs, displayScale: environment.displayScale, accentColor: Color.accentColor.resolve(in: environment))
    }

    static func dismantleNSView(_ scrollView: MacLibraryGridScrollView, coordinator: ()) {
        scrollView.gridView.endShowing()
    }
}

/// Scrolls the grid, which it lays out whenever its own size changes and whenever another part comes into view.
final class MacLibraryGridScrollView: NSScrollView {
    let gridView = MacLibraryGridView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        verticalScrollElasticity = .allowed
        horizontalScrollElasticity = .none
        documentView = gridView
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(shownPartDidChange), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only.") }

    // The library around the grid holds the keyboard (`LibraryGridKeyboard`).
    override var acceptsFirstResponder: Bool { false }

    override func layout() {
        super.layout()
        gridView.layOut()
    }

    @objc private func shownPartDidChange() { gridView.shownPartDidChange() }
}
#endif
