/**
 * File: LibraryTile.swift
 * -----------------------
 * Layer: UI
 * Description: One folder or file of the library's grid on the Mac, as the Finder shows it: its picture, its name and
 *              its date.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

#if os(macOS)
/// One folder or file, as the Files app's grid shows it: its picture, its name, and its date.
/// Touch and hold (or a secondary click) opens the item's menu. While several tiles are
/// being chosen, a click chooses the tile instead of opening it; otherwise it highlights the tile and
/// a double-click opens it, as in the Finder. The iPad and the iPhone show their tiles in the reused
/// cells of a collection view (`LibraryCollectionGrid`, `LibraryGridCell`).
struct LibraryTile: View {
    let entry: VaultEntry
    let library: LibraryModel
    let entries: LibraryEntryPresentation
    /// The order the grid is sorted in, which decides the date under a file's name.
    let sortOrder: FileSortOrder
    let selection: LibraryTileSelection
    let open: () -> Void
    /// A click or tap that chooses the tile; a plain one acts as the platform's plain click does.
    let choose: (LibrarySelection.Gesture) -> Void
    let dropActions: LibraryDropActions
    let findPictures: (String) async -> [VaultPath]
    /// Set while the tile's name is renamed in place.
    var renaming: LibraryTileRenaming?
    /// On the Mac, the menu for every chosen tile while this one is among several.
    var chosenItemsMenu: LibrarySelectionMenuItems?
    @State private var isDropTargeted = false

    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.noteIcons) private var noteIcons
    /// Whether VoiceOver or Switch Control runs: only then are the menu's actions made for each tile as it appears.
    @Environment(\.accessibilityEnabled) private var isAssistiveTechnologyRunning

    private var artworkHeightPoints: CGFloat { LibraryTileSize.artworkHeight(textScale: textScale) }

    /// A plain click chooses the tile alone, as in the Finder.
    fileprivate static let plainChoiceGesture = LibrarySelection.Gesture.replace

    var body: some View {
        let isBookmarked = entries.isBookmarked(entry.path)
        Button { choose(Self.plainChoiceGesture) } label: { card(isBookmarked: isBookmarked) }
        // As the Finder's icons: a click highlights, and the pointer over one changes nothing.
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LibraryTileWording.spokenLabel(of: entry, displayName: entries.displayName(entry.path), in: library, sortOrder: sortOrder))
        // The favorite state is spoken once, as the value; the star beside the date is decoration.
        .accessibilityValue(isBookmarked ? "Bookmarked" : "")
        .accessibilityAddTraits(selection.isMarked ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(selection.isSelecting ? (selection == .chosen ? "Deselects it." : "Selects it.") : "")
        .accessibilityActions {
            // The context menu's actions, which VoiceOver offers as custom actions too. Making them reads the workspace for
            // every tile that scrolls on screen, so they are made only while an assistive technology can offer them (HUNT-390).
            if !selection.isSelecting, isAssistiveTechnologyRunning {
                ForEach(entries.accessibilityActions(entry)) { entryAction in Button(entryAction.title, action: entryAction.perform) }
            }
        }
        .modifier(MacTileClicks(isSelecting: selection.isSelecting, open: open, choose: choose))
        .draggable(containerItemID: entry.path.rawValue)
        .modifier(FolderTileDropTarget(entry: entry, actions: dropActions, isTargeted: $isDropTargeted))
        .task(id: isDropTargeted) {
            // A folder held under a drag opens, as in the Finder, so the folders inside it can be reached.
            guard isDropTargeted, LibraryFolderSpringLoading.opens(entry.path, draggedRawPaths: library.draggedRawPaths) else { return }
            do { try await LiveApplicationClock().sleep(for: FolderSpringLoading.delay) } catch { return } // The drag moved on.
            open()
        }
        .modifier(LibraryTileMenu(entry: entry, library: library, entries: entries, isMenuAvailable: offersOwnMenu,
                                  chosenItemsMenu: chosenItemsMenu, findPictures: findPictures))
        // On the name's line, outside the tile's button, drag and double-click, which would take the field's clicks; the
        // hidden date below keeps it there.
        .overlay(alignment: .bottom) { nameField }
    }

    /// On the iPad and the iPhone the bar over the grid holds the actions while tiles are chosen. On the Mac a right-click
    /// works on a tile then too, as in the Finder.
    private var offersOwnMenu: Bool { SettingsDevice.current == .mac || !selection.isSelecting }

    /// The picture and the caption under it, on the mark of a chosen tile.
    private func card(isBookmarked: Bool) -> some View {
        VStack(spacing: 6) {
            artwork
                .scaleEffect(isDropTargeted && !GraphiteMotion.isReduced ? LibraryFolderSpringLoading.targetedArtworkScale : 1)
                .frame(height: artworkHeightPoints)
                .padding(6)
                .background {
                    if isDropTargeted { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.fill.secondary).transition(.opacity) }
                }
                .animation(GraphiteMotion.animation(for: .control), value: isDropTargeted)
                .overlay(alignment: .bottomTrailing) { selectionMark }
            caption(isBookmarked: isBookmarked)
                .opacity(renaming == nil ? 1 : 0)
        }
        .padding(4)
        .background {
            if selection.isMarked {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.18)).transition(.opacity)
            }
        }
        .animation(GraphiteMotion.spring(for: .control), value: selection)
        .contentShape(Rectangle())
    }

    /// The name as a field while the tile is renamed, where the name shows.
    @ViewBuilder private var nameField: some View {
        if let renaming {
            VStack(spacing: 6) {
                LibraryTileNameField(renaming: renaming)
                Text(subtitle).font(.caption).hidden()
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
        }
    }

    /// The name with a folder's tag dots, then the date and the bookmark star.
    private func caption(isBookmarked: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                // Tag dots, as Finder and Files show them beside a name.
                if entry.isDirectory {
                    ForEach(Array(library.folderLooks.tagColors(of: entry.path).prefix(3).enumerated()), id: \.offset) { _, tagColor in
                        Circle().fill(tagColor.tileColor).frame(width: 9, height: 9).accessibilityHidden(true)
                    }
                } else if let noteIcon = noteIcons?.icon(of: entry.path) {
                    NoteIconImage(icon: noteIcon, pointSize: 13)
                }
                Text(entries.displayName(entry.path))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? Self.accessibilityNameLineLimit : 2)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 3) {
                if isBookmarked { Image(systemName: "star.fill").imageScale(.small).accessibilityHidden(true) }
                Text(subtitle)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// Names wrap to this many lines at accessibility text sizes, so a long name is read in full.
    private static let accessibilityNameLineLimit = 6

    private var subtitle: String { LibraryTileWording.subtitle(of: entry, in: library, sortOrder: sortOrder) }

    /// The empty circle of a tile that can be chosen, and the checked one of a chosen tile.
    @ViewBuilder private var selectionMark: some View {
        if selection.isSelecting {
            Image(systemName: selection == .chosen ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .contentTransition(.symbolEffect(.replace))
                .symbolRenderingMode(selection == .chosen ? .palette : .monochrome)
                .foregroundStyle(selection == .chosen ? Color.white : Color.secondary, Color.accentColor)
                .background { if selection != .chosen { Circle().fill(.background.opacity(0.7)) } }
                .padding(4)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var artwork: some View {
        if entry.isDirectory {
            LibraryFolderTileArtwork(folder: entry.path, looks: library.folderLooks, symbolPointSize: artworkHeightPoints * 0.8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            LibraryFileTileArtwork(entry: entry, library: library)
        }
    }
}

/// A file tile's picture, read from the library's previews in a view of its own: the previews of the tiles on screen are
/// one dictionary, and a tile reading it in its own body was drawn again, caption and all, each time any tile's preview
/// arrived (HUNT-390). Now only these small views are.
private struct LibraryFileTileArtwork: View {
    let entry: VaultEntry
    let library: LibraryModel

    var body: some View {
        LibraryFileArtwork(entry: entry, preview: library.visiblePreviews[entry.path])
    }
}

/// A tile's clicks on the Mac, as the Finder's icons take them: a plain click only highlights or chooses, a double-click
/// opens, and VoiceOver's press opens as a double-click does. ⌘-click toggles and ⇧-click extends the choice; they are
/// gestures that take precedence over the button, which a plain click still reaches.
private struct MacTileClicks: ViewModifier {
    let isSelecting: Bool
    let open: () -> Void
    let choose: (LibrarySelection.Gesture) -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityAction { if isSelecting { choose(LibraryTile.plainChoiceGesture) } else { open() } }
            .simultaneousGesture(TapGesture(count: 2).onEnded { open() })
            .highPriorityGesture(TapGesture().modifiers(.command).onEnded { choose(.toggle) })
            .highPriorityGesture(TapGesture().modifiers(.shift).onEnded { choose(.extendRange) })
    }
}

/// A tile's menu, the file tree's own, with Customize Folder… for a folder, which opens Finder's folder popover over the
/// tile. While several tiles are being chosen the selection bar holds the actions and the tile has no menu, except on the
/// Mac, where a chosen tile's menu is for every chosen one.
private struct LibraryTileMenu: ViewModifier {
    let entry: VaultEntry
    let library: LibraryModel
    let entries: LibraryEntryPresentation
    let isMenuAvailable: Bool
    let chosenItemsMenu: LibrarySelectionMenuItems?
    let findPictures: (String) async -> [VaultPath]
    @State private var isCustomizing = false

    // A file tile never customizes a folder, so only a folder tile carries the popover and its action: a popover kept on
    // every tile of a scrolled folder was built with each row that appeared (HUNT-390). A tile is a folder or a file for
    // its whole life, so the two branches never swap under the same tile.
    @ViewBuilder func body(content: Content) -> some View {
        if entry.isDirectory {
            content.contextMenu { menuItems }
                .accessibilityAction(named: "Customize Folder") { if isMenuAvailable { isCustomizing = true } }
                .popover(isPresented: $isCustomizing) {
                    LibraryFolderCustomization(folder: entry.path, folderName: entries.displayName(entry.path), library: library, findPictures: findPictures)
                }
        } else {
            content.contextMenu { menuItems }
        }
    }

    @ViewBuilder private var menuItems: some View {
        if let chosenItemsMenu {
            chosenItemsMenu
        } else if isMenuAvailable {
            if entry.isDirectory {
                Button("Customize Folder…", systemImage: "paintpalette") { isCustomizing = true }
                Divider()
            }
            entries.menu(entry)
        }
    }
}

/// A folder tile takes items dragged onto it: vault items move into the folder, and files from
/// other apps are copied into it. A file tile takes nothing.
private struct FolderTileDropTarget: ViewModifier {
    let entry: VaultEntry
    let actions: LibraryDropActions
    @Binding var isTargeted: Bool

    func body(content: Content) -> some View {
        if entry.isDirectory {
            content.modifier(LibraryDropDestination(folder: entry.path, actions: actions, isTargeted: $isTargeted))
        } else {
            content
        }
    }
}
#endif
