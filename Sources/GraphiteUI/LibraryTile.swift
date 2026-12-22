/**
 * File: LibraryTile.swift
 * -----------------------
 * Layer: UI
 * Description: One folder or file of the library's grid, as the Files app shows it: its picture, its name and its date.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// Whether a tile is being chosen along with others, and if so whether it is chosen; on the Mac, whether it is highlighted
/// outside choosing.
enum LibraryTileSelection: Equatable {
    case notSelecting
    case unchosen
    case chosen
    /// Highlighted by a click or a key on the Mac, without choosing several, as the Finder highlights an icon.
    case highlighted

    var isSelecting: Bool { self == .unchosen || self == .chosen }
    /// Drawn with the selection's tint.
    var isMarked: Bool { self == .chosen || self == .highlighted }
}

/// One folder or file, as the Files app's grid shows it: its picture, its name, and its date.
/// Touch and hold (or a secondary click) opens the item's menu. While several tiles are
/// being chosen, a tap chooses the tile instead of opening it. On the Mac a click highlights
/// the tile and a double-click opens it, as in the Finder.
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
    @State private var isDropTargeted = false

    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.noteIcons) private var noteIcons
    /// Whether VoiceOver or Switch Control runs: only then are the menu's actions made for each tile as it appears.
    @Environment(\.accessibilityEnabled) private var isAssistiveTechnologyRunning

    /// The picture's height at the default text size; the folder symbol fills most of it.
    static let baseArtworkHeightPoints: CGFloat = 120
    /// Larger text makes the tile larger with it, up to this factor, so a column still fits the screen.
    static let maximumTextScale: CGFloat = 2

    private var artworkHeightPoints: CGFloat { Self.baseArtworkHeightPoints * min(textScale, Self.maximumTextScale) }

    /// A plain click on the Mac chooses the tile alone, as in the Finder; a tap toggles it.
    fileprivate static var plainChoiceGesture: LibrarySelection.Gesture {
        #if os(macOS)
        .replace
        #else
        .toggle
        #endif
    }

    var body: some View {
        let isBookmarked = entries.isBookmarked(entry.path)
        Button(action: activate) { card(isBookmarked: isBookmarked) }
        #if os(iOS)
        .buttonStyle(.pressedFeedback)
        .pointerHoverHighlight(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        #else
        // As the Finder's icons: a click highlights, and the pointer over one changes nothing.
        .buttonStyle(.plain)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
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
        #if os(macOS)
        .modifier(MacTileClicks(isSelecting: selection.isSelecting, open: open, choose: choose))
        #endif
        .draggable(containerItemID: entry.path.rawValue)
        .modifier(FolderTileDropTarget(entry: entry, actions: dropActions, isTargeted: $isDropTargeted))
        .modifier(LibraryTileMenu(entry: entry, library: library, entries: entries, isMenuAvailable: !selection.isSelecting, findPictures: findPictures))
        // On the name's line, outside the tile's button, drag and double-click, which would take the field's clicks; the
        // hidden date below keeps it there.
        .overlay(alignment: .bottom) { nameField }
    }

    /// The picture and the caption under it, on the mark of a chosen tile.
    private func card(isBookmarked: Bool) -> some View {
        VStack(spacing: 6) {
            artwork
                .frame(height: artworkHeightPoints)
                .padding(6)
                .background {
                    if isDropTargeted { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.fill.secondary) }
                }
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

    /// A folder says how many items it holds, as the Files app does; a file says the date its listing is sorted by.
    private var subtitle: String {
        if entry.isDirectory, let itemCount = library.folderItemCounts.counts[entry.path] { return LibraryTileSpokenLabel.itemCountText(itemCount) }
        return Self.dateStyle.format(sortOrder.shownDate(of: entry))
    }

    /// The date under a file's name; one style for every tile, rather than one made each time a tile is drawn.
    private static let dateStyle = Date.FormatStyle(date: .abbreviated, time: .omitted)

    private func activate() {
        #if os(macOS)
        choose(Self.plainChoiceGesture)
        #else
        if selection.isSelecting { choose(Self.plainChoiceGesture) } else { open() }
        #endif
    }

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

    /// A file as name, kind and date; a folder as name, look and item count.
    private var accessibilityTitle: String {
        let name = entries.displayName(entry.path)
        guard entry.isDirectory else {
            let dateText = sortOrder.shownDate(of: entry).formatted(date: .abbreviated, time: .shortened)
            return LibraryTileSpokenLabel.file(name: name, kind: entry.kind.libraryTitle, modifiedText: dateText)
        }
        return LibraryTileSpokenLabel.folder(name: name, lookDescription: library.folderLooks.shownLook(of: entry.path).style?.spokenDescription,
                                             itemCount: library.folderItemCounts.counts[entry.path])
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
/// gestures that take precedence over the button, which a plain click still reaches. On the iPad a tap only chooses or
/// opens: a gesture reading the keys held at the touch stopped the grid from scrolling.
#if os(macOS)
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
#endif

/// A tile's menu, the file tree's own, with Customize Folder… for a folder, which opens
/// Finder's folder popover over the tile (a sheet on the iPhone). While several tiles are
/// being chosen the selection bar holds the actions and the tile has no menu.
private struct LibraryTileMenu: ViewModifier {
    let entry: VaultEntry
    let library: LibraryModel
    let entries: LibraryEntryPresentation
    let isMenuAvailable: Bool
    let findPictures: (String) async -> [VaultPath]
    @State private var isCustomizing = false

    // A file tile never customizes a folder, so only a folder tile carries the popover and its action: a popover kept on
    // every tile of a scrolled folder was built with each row that appeared (HUNT-390). A tile is a folder or a file for
    // its whole life, so the two branches never swap under the same tile.
    @ViewBuilder func body(content: Content) -> some View {
        if entry.isDirectory {
            customizable(content.contextMenu { menuItems })
        } else if SettingsDevice.current == .pad {
            // A tile is small on an iPad's screen, and the menu has room for the page above it.
            content.contextMenu { menuItems } preview: {
                LibraryTileMenuPreview(entry: entry, displayName: entries.displayName(entry.path), library: library)
            }
        } else {
            content.contextMenu { menuItems }
        }
    }

    @ViewBuilder private var menuItems: some View {
        if isMenuAvailable {
            if entry.isDirectory {
                Button("Customize Folder…", systemImage: "paintpalette") { isCustomizing = true }
                Divider()
            }
            entries.menu(entry)
        }
    }

    private func customizable(_ content: some View) -> some View {
        content
            .accessibilityAction(named: "Customize Folder") { if isMenuAvailable { isCustomizing = true } }
            .popover(isPresented: $isCustomizing) {
                FolderCustomizationPopover(folderName: entries.displayName(entry.path), style: library.folderLooks.shownLook(of: entry.path).style,
                                           previewImage: library.folderLooks.tileImages[entry.path], pictureActions: pictureActions) { style in
                    Task { await library.setStyle(style, for: entry.path) }
                }
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.medium, .large])
            }
    }

    private var pictureActions: FolderPictureActions {
        let library = library
        let folder = entry.path
        let looks = library.folderLooks
        return FolderPictureActions(findVaultPictures: findPictures,
                                    readVaultPicture: { path in try await library.pictureData(at: path) },
                                    applyPicture: { picture, layout, color in await library.setPicture(picture, layout: layout, color: color, for: folder) },
                                    drawPreview: { style in await looks.image(for: style) },
                                    drawFolderArt: { color in await looks.folderArt(color: color) })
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
