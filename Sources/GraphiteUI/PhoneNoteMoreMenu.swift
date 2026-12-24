/**
 * File: PhoneNoteMoreMenu.swift
 * -----------------------------
 * Layer: UI
 * Description: The phone's note menu (•••), laid out by `PhoneNoteMenuLayout` so it fits one screen without scrolling and
 *              has no submenu inside a submenu: Share, Copy Link and Bookmark in one row, then writing, the page, the file
 *              and Settings, and Delete alone at the end.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the phone's note menu does, and for which note.
struct PhoneNoteMenuCommands {
    let path: VaultPath
    /// What the menu can offer, from the core plugins that are on; Settings is added by the menu (`openSettingsFromNote`).
    let offer: PhoneNoteMenuOffer
    /// Offers the note's forms to share (`NoteShareSheet`).
    let share: () -> Void
    let copyLink: () -> Void
    let toggleBookmark: (() -> Void)?
    let isBookmarked: Bool
    let foldAll: () -> Void
    let unfoldAll: (() -> Void)?
    let showGraph: (() -> Void)?
    /// Show on Map; nil where the Map View core plugin is off.
    let showOnMap: (() -> Void)?
    let rename: () -> Void
    let move: () -> Void
    let makeCopy: () -> Void
    /// Whether a phone opens the vault on this note when nothing was left open (`WorkspaceModel.openingNote`).
    let isOpeningNote: Bool
    let toggleOpeningNote: () -> Void
    let saveNow: () -> Void
    /// Save All Images to Photos; nil where Graphite does not save to the photo library.
    let saveImagesToPhotos: SaveNoteImagesCommand?
    let showFileRecovery: (() -> Void)?
    let delete: () -> Void
    let pluginHost: CommunityPluginHost
}

extension WorkspaceModel {
    /// The phone's note menu's commands for `session`'s note.
    /// - Parameters:
    ///   - rename: The window's Rename for the note on screen; nil renames through the file's sheet.
    ///   - showLinksSheet: Opens the Links and Outline sheet, which Graph sets to its graph first.
    func phoneNoteMenuCommands(for session: MarkdownSession, rename: DocumentRenameAction?, showLinksSheet: @escaping () -> Void) -> PhoneNoteMenuCommands {
        let path = session.path
        return PhoneNoteMenuCommands(
            path: path, offer: phoneNoteMenuOffer, share: { self.shareNote(at: path) },
            copyLink: { Task { Pasteboard.copy(await self.linkToCopy(for: path)) } },
            toggleBookmark: preferences.isEnabled(.bookmarks) ? { Task { await self.toggleBookmark(path) } } : nil,
            isBookmarked: bookmarks.fileBookmark(for: path) != nil,
            foldAll: { session.foldAll() }, unfoldAll: session.foldedKeys.isEmpty ? nil : { session.unfoldAll() },
            showGraph: preferences.isEnabled(.graph) ? {
                self.sidePanels.inspectorPanel = .graph
                showLinksSheet()
            } : nil,
            showOnMap: preferences.isEnabled(.map) ? { self.showOnMap(path) } : nil,
            rename: { if let rename { rename.rename() } else { self.perform(.rename, on: path) } },
            move: { self.perform(.moveTo, on: path) }, makeCopy: { self.perform(.makeCopy, on: path) },
            isOpeningNote: openingNote == path, toggleOpeningNote: { self.toggleOpeningNote(path) },
            saveNow: { Task { try? await session.save() } }, // A failed save says so through the session and keeps the text.
            saveImagesToPhotos: saveNoteImagesCommand(for: session),
            showFileRecovery: preferences.isEnabled(.fileRecovery) ? { self.fileRecoveryRequest = FileRecoveryRequest(path: path) } : nil,
            delete: { self.perform(.delete, on: path) }, pluginHost: communityPlugins)
    }
}

/// The Format and Insert menus' entries, the keyboard bar's and the selection menu's too (`EditorContextMenuContent`).
struct PhoneNoteMenuEntries {
    let format: [EditorContextMenuEntry]
    let insert: [EditorContextMenuEntry]

    init(format: [EditorContextMenuEntry], insert: [EditorContextMenuEntry]) {
        self.format = format
        self.insert = insert
    }

    @MainActor init(actions: EditorContextMenuActions, editorActions: EditorActions) {
        self.init(format: EditorContextMenuContent.formatMenuEntries(actions: actions),
                  insert: EditorContextMenuContent.insertMenuEntries(actions: actions, editorActions: editorActions))
    }
}

/// The phone's note menu (•••).
struct PhoneNoteMoreMenu: View {
    /// Format and Insert are greyed while the note is read, so the menu keeps its shape between the views.
    let isEditing: Bool
    let commands: PhoneNoteMenuCommands
    /// Starts a new property (the Add Property sheet, where the icon and the cover are kinds of property too); offered while
    /// the Properties core plugin is on.
    let addProperty: () -> Void
    /// Made when the menu is drawn, and only while the note is written.
    let menuEntries: () -> PhoneNoteMenuEntries
    @Environment(\.openSettingsFromNote) private var openSettings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var offer: PhoneNoteMenuOffer {
        var offer = commands.offer
        offer.offersSettings = openSettings != nil
        return offer
    }

    var body: some View {
        ForEach(Array(PhoneNoteMenuLayout.sections(for: offer).enumerated()), id: \.offset) { _, section in
            Section {
                ForEach(section, id: \.self) { entry in row(for: entry) }
            }
        }
    }

    @ViewBuilder private func row(for entry: PhoneNoteMenuEntry) -> some View {
        switch entry {
        case .sharing: sharingRow
        case .writing: writingMenus
        case .view: viewMenu
        case .fileActions: fileActionsRow
        case .settings:
            if let openSettings { Button("Settings", menuSymbol: "gearshape", action: openSettings.open) }
        case .delete:
            Button("Delete", systemImage: VaultEntryAction.delete.systemImage, role: .destructive, action: commands.delete)
        }
    }

    /// Format, Insert and Add Property side by side; Format's Color and Paragraph are sections of Format here, not submenus.
    /// An empty menu is left out of the menu altogether, so the read note's Format and Insert hold a line saying why.
    @ViewBuilder private var writingMenus: some View {
        let entries = isEditing ? menuEntries() : PhoneNoteMenuEntries(format: [], insert: [])
        PhoneNoteMenuRowOfThree {
            Menu {
                if isEditing { EditorMenuEntriesView(entries: entries.format, showsSubmenusInline: true) } else { writingOnlyLine }
            } label: { Label("Format", systemImage: "textformat") }
            Menu {
                if isEditing { EditorMenuEntriesView(entries: entries.insert) } else { writingOnlyLine }
            } label: { Label("Insert", systemImage: "paperclip") }
            if offer.offersNoteAdditions {
                Button(action: addProperty) {
                    Label {
                        Text(PhoneNoteMenuRowTitle.addProperty.title(isInRowOfThree: PhoneNoteMenuRowTitle.fitsRowOfThree(at: dynamicTypeSize)))
                            .accessibilityLabel(PhoneNoteMenuRowTitle.addProperty.spoken)
                    } icon: { Image(systemName: "list.bullet.rectangle") }
                }
            }
        }
    }

    private var writingOnlyLine: some View {
        Button("Choose Live Preview or Source to Write", systemImage: "long.text.page.and.pencil") {}.disabled(true)
    }

    private var sharingRow: some View {
        PhoneNoteMenuRowOfThree {
            Button("Share", systemImage: "square.and.arrow.up", action: commands.share)
            Button("Copy Link", systemImage: "link", action: commands.copyLink)
            if let toggleBookmark = commands.toggleBookmark {
                // The filled symbol says the note is bookmarked; "Bookmarked" broke as "Book-marked" under it at XL.
                let title = commands.isBookmarked ? PhoneNoteMenuRowTitle.removeBookmark : PhoneNoteMenuRowTitle.bookmark
                Button(action: toggleBookmark) {
                    Label {
                        Text(title.title(isInRowOfThree: PhoneNoteMenuRowTitle.fitsRowOfThree(at: dynamicTypeSize))).accessibilityLabel(title.spoken)
                    } icon: { Image(systemName: commands.isBookmarked ? "bookmark.fill" : "bookmark") }
                }
            }
        }
    }

    /// Folding, the graph and the note's place on the map, changed rarely on a phone. Narrow and Wide are left out: a phone's screen is narrower than
    /// the narrow page, so they changed nothing there (the iPhone review of 2026-12-02 compared the two pixel by pixel).
    private var viewMenu: some View {
        Menu("View", menuSymbol: "eye") {
            Section {
                Button("Fold All", menuSymbol: "rectangle.compress.vertical", action: commands.foldAll)
                Button("Unfold All", menuSymbol: "rectangle.expand.vertical") { commands.unfoldAll?() }
                    .disabled(commands.unfoldAll == nil)
            }
            if let showGraph = commands.showGraph {
                Button("Graph", menuSymbol: "point.3.filled.connected.trianglepath.dotted", action: showGraph)
            }
            if let showOnMap = commands.showOnMap {
                Button("Show on Map", menuSymbol: "map", action: showOnMap)
            }
        }
    }

    private var fileActionsRow: some View {
        PhoneNoteMenuRowOfThree {
            Button("Rename", systemImage: VaultEntryAction.rename.systemImage, action: commands.rename)
            Button("Move", systemImage: VaultEntryAction.moveTo.systemImage, action: commands.move)
            fileCommandsMenu
        }
    }

    private var fileCommandsMenu: some View {
        Menu {
            Button(VaultEntryAction.makeCopy.title(otherSideTitle: ""), menuSymbol: VaultEntryAction.makeCopy.systemImage, action: commands.makeCopy)
            NotePDFExportButton()
            if let saveImagesToPhotos = commands.saveImagesToPhotos { SaveNoteImagesButton(command: saveImagesToPhotos) }
            NoteSaveAsTemplateButton()
            NotePresentationButton()
            // Chosen once in a while, so it is here with the file's rarer commands and not in the menu itself.
            Button(commands.isOpeningNote ? "Remove as Opening Note" : "Set as Opening Note",
                   menuSymbol: commands.isOpeningNote ? "door.left.hand.closed" : "door.left.hand.open", action: commands.toggleOpeningNote)
            if let showFileRecovery = commands.showFileRecovery {
                Button("File Recovery…", menuSymbol: "clock.arrow.circlepath", action: showFileRecovery)
            }
            Button("Save Now", menuSymbol: "square.and.arrow.down", action: commands.saveNow)
            CommunityPluginFileActionsButton(host: commands.pluginHost, path: commands.path, source: "more-options")
        } label: { Label("File", systemImage: "doc") }
    }
}

/// Three buttons side by side, their titles under their symbols, at the text sizes where each title's words fit a third of
/// the menu; at larger sizes the same buttons as rows of their own, so no word breaks in its middle ("Book-mark" at XXL in
/// the iPhone review of 2026-12-02). The accessibility sizes list them as rows either way.
private struct PhoneNoteMenuRowOfThree<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if PhoneNoteMenuRowTitle.fitsRowOfThree(at: dynamicTypeSize) { ControlGroup(content: content) } else { content() }
    }
}

/// Opens Settings from a note's menu on the phone, where the file list's gear is a screen away. Like
/// `DocumentRenameAction`, any two values are equal, so views that read it do not update needlessly.
struct SettingsOpeningAction: Equatable {
    let open: () -> Void
    static func == (leftAction: SettingsOpeningAction, rightAction: SettingsOpeningAction) -> Bool { true }
}

extension EnvironmentValues {
    /// Set by the window on a phone; nil elsewhere, where Settings has its own menu command or the sidebar's gear.
    @Entry var openSettingsFromNote: SettingsOpeningAction? = nil
}
