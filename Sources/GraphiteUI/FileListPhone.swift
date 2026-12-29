/**
 * File: FileListPhone.swift
 * -------------------------
 * Layer: UI
 * Description: What the phone's file list adds to its rows: swipe actions (the iPad's sidebar rows have the same ones), the
 *              sort menu beside the filter, an icon for each kind of file and folder, the mark on the open note, the one New
 *              flow the list and the bottom bar share, and the list's bottom bar with its search field and New Note.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the swipes of a file row offer, one description for the iPhone's list and the iPad's sidebar.
enum FileRowSwipePlan {
    /// From the right, the first of them a full swipe's: Delete, then Move.
    static let trailing: [VaultEntryAction] = [.delete, .moveTo]

    /// From the left: Bookmark or Remove Bookmark; nil while the Bookmarks core plugin is off (`isBookmarked` is nil then).
    static func leading(isBookmarked: Bool?) -> VaultEntryAction? {
        isBookmarked.map { isBookmarked in isBookmarked ? .removeBookmark : .bookmark }
    }

    /// The colour of an action's button, as Mail's are: Delete red, Move indigo, Bookmark orange.
    static func tint(of action: VaultEntryAction) -> Color {
        switch action {
        case .delete: .red
        case .moveTo: .indigo
        case .bookmark, .removeBookmark: .orange
        case .openInNewTab, .openOnOtherSide, .rename, .makeCopy: .accentColor
        }
    }

    /// Whether the device's file list has swipes: the iPhone's list and the iPad's sidebar do, the Mac's file tree is clicked.
    static func isOffered(on device: SettingsDevice) -> Bool { device != .mac }
}

/// Swipe actions of a row, as Mail's rows have them (`FileRowSwipePlan`): from the right Delete (a full swipe deletes) and
/// Move, from the left Bookmark. The system decides a full swipe from where the finger was heading and ticks when it passes
/// the threshold. They act at once and offer Undo (`FileUndoBar`); only deleting for good, or into a trash Undo cannot reach,
/// asks first. The iPhone's list and the iPad's sidebar have them, at any width.
struct FileRowSwipeActions: ViewModifier {
    let isEnabled: Bool
    /// Whether the row's file is bookmarked, or nil while the Bookmarks core plugin is off; read in this view's own body.
    let isBookmarked: () -> Bool?
    let perform: (VaultEntryAction) -> Void

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if isEnabled {
                    // Not a destructive role: that makes the list remove the row itself at once, before the file is gone and
                    // the listing changes, and the collection view then fails its own consistency check.
                    ForEach(FileRowSwipePlan.trailing) { action in swipeButton(for: action) }
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                if isEnabled, let action = FileRowSwipePlan.leading(isBookmarked: isBookmarked()) { swipeButton(for: action) }
            }
    }

    private func swipeButton(for action: VaultEntryAction) -> some View {
        Button(action.title(otherSideTitle: ""), systemImage: action.systemImage) { perform(action) }
            .tint(FileRowSwipePlan.tint(of: action))
    }
}

/// The list's sort order one tap away, beside the filter field: a button whose menu lists the six orders.
struct FileSortMenuButton: View {
    @Binding var sortOrder: FileSortOrder

    var body: some View {
        Menu {
            Picker("Sort Order", selection: $sortOrder) {
                ForEach(FileSortOrder.allCases) { order in Text(order.title).tag(order) }
            }
            .pickerStyle(.inline)
        } label: {
            // The label is the touch area: a 36-point label inside a 44-point frame took taps only on the 36 (iPhone review, 2026-12-03).
            Label("Sort Order", systemImage: "arrow.up.arrow.down").labelStyle(.iconOnly).font(.system(size: 18))
                .frame(width: PhoneTapTargets.minimumSide, height: PhoneTapTargets.minimumSide)
                .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityValue(sortOrder.title)
    }
}

/// What VoiceOver reads of a folder's row: its name, whether it is open, and an action to open or close it, named as the
/// rotor's actions list it. The row's decorations (its folder icon, its disclosure chevron) are hidden where they are drawn.
struct FolderRowAccessibility: ViewModifier {
    let name: String
    let isExpanded: Bool
    let toggle: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(name)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityAction(named: isExpanded ? "Collapse" : "Expand", toggle)
    }
}

extension VaultEntry {
    /// The symbol a phone's list draws before the name of a file or folder that has no icon of its own.
    var listSymbol: String {
        isDirectory ? "folder" : kind.listSymbol(fileExtension: path.fileExtension)
    }
}

extension DocumentKind {
    /// The symbol drawn before a file's name in a list (the phone's file list, a base's table).
    func listSymbol(fileExtension: String) -> String {
        switch self {
        case .markdown: "doc.text"
        case .pdf: "doc.richtext"
        case .image: "photo"
        case .media: DocumentKind.videoFileExtensions.contains(fileExtension) ? "film" : "waveform"
        case .base: "tablecells"
        case .canvas: "rectangle.3.group"
        case .other: "doc"
        }
    }
}

extension WorkspaceModel {
    var fileSortOrderBinding: Binding<FileSortOrder> {
        Binding(get: { self.vaultSettings.fileSortOrder }, set: { sortOrder in
            self.setFileSortOrder(sortOrder)
        })
    }

    /// What the New menu's choices do. The one flow for making something new: the file list's New button and a pull down
    /// of the list use it, and the bottom bar's New button should present `NewItemButton` with these actions, so that
    /// the same menu opens and a name is typed in the same place (a row of the list when it shows, else the sheet).
    func newItemActions(directory: VaultPath? = nil, creation: Binding<CreationRequest?>) -> NewItemActions {
        NewItemActions(directory: directory,
                       create: { kind, folder in creation.wrappedValue = self.creationSheet(kind, in: folder) },
                       openDailyNote: { Task { await self.openDailyNote() } },
                       newFolder: { folder in self.requestNewFolder(in: self.newFileDirectory(folder)) },
                       importFiles: { sources, folder in Task { await self.importFiles(from: sources, into: self.newFileDirectory(folder)) } },
                       saveScannedNotebook: scannedNotebookSaver(),
                       reportProblem: { [weak self] message in self?.errorMessage = message },
                       savePicture: pictureSaver(), canTakePhoto: WorkspaceModel.canTakePhotos, importFromAnotherApp: chooseNoteAppExport,
                       createNoteFromTemplate: { [weak self] in self?.requestNewNoteFromTemplate() })
    }

    /// Starts a new note in the vault's folder for new notes: what the New menu's first choice does, and the phone's New
    /// Note and pull down of the list. Undo is offered in the list, as a pull can go further than meant.
    func beginNewNote(creation: Binding<CreationRequest?>) {
        creation.wrappedValue = creationSheet(.note, offersUndo: true)
    }

    /// The open note, when the list shows its row: every folder above it open, no search or filter. The list scrolls to
    /// it then. Folders are not opened for it: a note opened from a link or a search showed inside its folders when the
    /// list came back (decided 2026-12-07: the list shows a note's place only when asked, with Home's Show in File List).
    func openNoteShownInFileTree() -> VaultPath? {
        guard let path = selection, sidebarSearch.query.isEmpty, !fileTreeContents.filter.isFiltering else { return nil }
        return areFoldersOpen(above: path) ? path : nil
    }

    /// Whether the file list shows this item's row once its folders have listed their contents: every folder above it is open.
    func areFoldersOpen(above path: VaultPath) -> Bool {
        var folder = path.parent
        while !folder.rawValue.isEmpty {
            guard expandedFolders.contains(folder) else { return false }
            folder = folder.parent
        }
        return true
    }
}

/// The icon a phone's list draws before a name: a folder in the accent color, a file in a quieter one, and a note's own
/// icon (`NoteIcon`) in the same slot, at the size of the body text, so its name lines up with the names around it.
struct FileTreeRowIcon: View {
    let symbol: String
    let isFolder: Bool
    var noteIcon: NoteIcon?
    @Environment(\.accent) private var accent
    /// The icon's slot grows with the text size, as the icon does.
    @ScaledMetric(relativeTo: .body) private var slotWidth: CGFloat = 22
    /// A note's icon at the body text's size, as the file's symbol is drawn.
    @ScaledMetric(relativeTo: .body) private var noteIconPointSize: CGFloat = 17

    var body: some View {
        Group {
            if let noteIcon {
                NoteIconImage(icon: noteIcon, pointSize: noteIconPointSize)
            } else {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(isFolder ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
            }
        }
        .frame(width: slotWidth)
        .accessibilityHidden(true)
    }
}

/// A file's row in the file tree: the slot of a folder's chevron, the icon a phone draws before every name, the name, and
/// what follows it. Beside a document no file has an icon of its own, so a note's icon goes in the chevron's slot and the
/// names still line up. On a phone the note's icon takes the place of the file's: drawn in the chevron's slot it stood
/// left of the other notes' icons and its name began 30 pt before theirs (reported 2026-12-11).
struct FileTreeFileRowLabel<Name: View, Trailing: View>: View {
    let depth: Int
    let listSymbol: String
    let noteIcon: NoteIcon?
    let isCompactList: Bool
    @ViewBuilder var name: Name
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        FileTreeRowLabel(depth: depth) {
            if let noteIcon, !isCompactList {
                NoteIconImage(icon: noteIcon, pointSize: FileTreeRowLabel<EmptyView, EmptyView>.markerWidth - 3)
            } else {
                Color.clear.frame(height: 1)
            }
        } title: {
            HStack(alignment: FileTreeRowLabel<EmptyView, EmptyView>.rowAlignment(at: dynamicTypeSize), spacing: 8) {
                if isCompactList { FileTreeRowIcon(symbol: listSymbol, isFolder: false, noteIcon: noteIcon) }
                name
            }
            trailing
        }
    }
}

/// Marks the row of the open note on a phone, whose list selects nothing while the list is in front: a tinted pill behind
/// the row, and the selected trait for VoiceOver. A row asks for the selection in its own body, so opening another note
/// redraws only the two rows that change.
struct OpenNoteMark: ViewModifier {
    let isEnabled: Bool
    let isOpen: () -> Bool
    @Environment(\.accent) private var accent

    func body(content: Content) -> some View {
        let isMarked = isEnabled && isOpen()
        content
            // The mark shows at once in the row tapped, in place of the tap's own highlight, and fades out of the row it
            // leaves: rows are far apart, so it does not travel. A mark that faded in stood still, not yet visible,
            // while the note was built.
            .background { RoundedRectangle(cornerRadius: 8).fill(accent.opacity(isMarked ? 0.16 : 0)).padding(.horizontal, -6) }
            .animation(isMarked ? nil : GraphiteMotion.spring(for: .control), value: isMarked)
            .accessibilityAddTraits(isMarked ? .isSelected : [])
    }
}

/// The phone's file list has Settings where a note's Back button was, so the second of two quick taps on Back landed on
/// Settings once the first had brought the list back (iPhone review, 2026-12-01). A tap there that comes this soon after
/// the list returned from a note was meant for Back, and does nothing.
enum BackButtonFollowUpTap {
    /// Longer than the interval of a quick double tap and the pop's own animation, shorter than a deliberate second tap.
    static let interval = Duration.milliseconds(600)

    /// Whether a tap at `time` on the button in Back's place is its own: the list has been in front long enough. Both times
    /// are readings of one monotonic clock (`ApplicationClock`).
    static func isOwnTap(at time: Duration, listReturnedAt: Duration?) -> Bool {
        guard let listReturnedAt else { return true }
        return time - listReturnedAt >= interval
    }
}

#if canImport(UIKit)
/// The phone's file list's bottom bar, laid out as Mail's and Notes' lists lay out theirs and as the note's own bar is
/// (`PhoneBottomBar`): the search field, then New Note, an accent circle. A tap starts a new note in the same flow as the
/// note's bar (`WorkspaceModel.beginNewNote(creation:)`). The other kinds stay in the list's New menu and its pull down.
struct FileListPhoneBottomBar: ToolbarContent {
    let isEnabled: Bool
    let accent: Color
    let newNote: () -> Void

    var body: some ToolbarContent {
        if isEnabled {
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
            ToolbarSpacer(.fixed, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                // The bar's own prominent button, tinted with the accent as the note's bar's New Note is: the system gives it
                // the bar's size and touch area, which a drawn circle does not get there (36 points).
                Button("New Note", systemImage: "square.and.pencil", action: newNote)
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .accessibilityIdentifier("fileListNewNote")
            }
        }
    }
}
#endif
