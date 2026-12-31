/**
 * File: WorkspaceLibrary.swift
 * ----------------------------
 * Layer: UI
 * Description: What the library view reads from and asks of a window.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.26
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The values and actions a `LibraryView` needs, made from the workspace by the views that
/// hold it, so the library itself depends on no workspace.
extension WorkspaceModel {
    var libraryVault: LibraryVault {
        LibraryVault(source: librarySource, title: title, sortOrder: vaultSettings.fileSortOrder, listingVersion: listings.everyFolderVersion,
            folderListingVersions: listings.folderVersions,
                     firstCreatedKind: preferences.library.firstCreatedKind, isPluginEnabled: preferences.isEnabled,
                     confirmsDeletion: vaultSettings.confirmsDeletion,
                     deletionMethod: vaultSettings.deletionMethod, side: vaultSide, savedFiles: librarySavedFiles)
    }

    /// The side the open vault's notes are laid out from: its "Right-to-left".
    var vaultSide: LayoutDirection { vaultSettings.runsFromRightToLeft ? .rightToLeft : .leftToRight }

    /// The files of the index's latest change, when it was a refresh of named files: what a save reports.
    private var librarySavedFiles: LibrarySavedFiles {
        let change = lastIndexChange
        return LibrarySavedFiles(version: indexVersion, paths: change?.version == indexVersion ? change?.paths : nil)
    }

    /// Makes the previews of the vault's files that the library's tiles and the tab overview's
    /// cards show.
    var libraryPreviewLoader: LibraryPreviewLoader? {
        guard let root = folderAccess?.root else { return nil }
        let index = index
        return LibraryPreviewLoader(root: root) { target, notePath in
            // An unresolved picture leaves the note's tile without one.
            guard let index else { return nil }
            return (try? await index.resolve(target, from: notePath))?.first // A failed lookup is no picture.
        }
    }

    private var librarySource: LibraryModel.Source? {
        guard let vaultIdentifier = currentVaultIdentifier, let store, let root = folderAccess?.root, let loader = libraryPreviewLoader else { return nil }
        let finderAttributes = FinderFolderAttributes(root: root)
        return LibraryModel.Source(vaultIdentifier: vaultIdentifier, store: store, finderAttributes: finderAttributes,
                                   folderLookChanges: processServices.folderLookChanges(forVault: vaultIdentifier)) { path, longerSidePixels in
            await loader.preview(of: path, longerSidePixels: longerSidePixels)
        }
    }

    func libraryActions(openFile: @escaping (VaultPath) -> Void, requestCreation: @escaping (CreationKind, VaultPath?) -> Void) -> LibraryActions {
        LibraryActions(openFile: openFile, requestCreation: requestCreation,
                       openDailyNote: { [weak self] in Task { await self?.openDailyNote() } },
                       newFolder: { [weak self] folder in self?.fileSheet = .newFolder(in: folder) },
                       importFiles: { [weak self] sources, folder in Task { await self?.importFiles(from: sources, into: folder) } },
                       importFromAnotherApp: { [weak self] folder in self?.chooseNoteAppExport(into: folder) },
                       createNoteFromTemplate: { [weak self] in self?.requestNewNoteFromTemplate() },
                       receiveDrop: { [weak self] providers, folder in self?.receiveDrag(providers, into: folder) ?? false },
                       saveScannedNotebook: scannedNotebookSaver(),
                       reportProblem: { [weak self] message in self?.errorMessage = message },
                       savePicture: pictureSaver(), canTakePhoto: Self.canTakePhotos,
                       moveItems: { [weak self] paths, folder in Task { await self?.move(paths, into: folder) } },
                       setSortOrder: { [weak self] sortOrder in self?.setFileSortOrder(sortOrder) },
                       findPictures: { [weak self] query in await self?.vaultPictures(matching: query) ?? [] },
                       deleteItems: { [weak self] paths in Task { await self?.delete(paths) } },
                       duplicateItems: { [weak self] paths in Task { await self?.duplicate(paths) } },
                       shareFiles: { [weak self] paths in Task { await self?.shareFiles(at: paths) } },
                       requestMove: { [weak self] paths in self?.fileSheet = .moveItems(paths) },
                       renameItem: { [weak self] path, name in await self?.rename(path, to: name) },
                       showKeyboardSelection: { [weak self] entries in
                           guard let self, fileTreeKeyboardSelection != entries else { return }
                           fileTreeKeyboardSelection = entries
                       },
                       attachNaming: { [weak self] naming in self?.registerLibraryNaming(naming) },
                       detachNaming: { [weak self] naming in self?.unregisterLibraryNaming(naming) })
    }

    func libraryEntryPresentation(requestCreation: @escaping (CreationKind, VaultPath) -> Void) -> LibraryEntryPresentation {
        // The iPad's library is a pane's home, away from the sidebar's Undo bar, so deleting from it asks first.
        let libraryShowsUndo = SettingsDevice.current != .pad
        return LibraryEntryPresentation(displayName: preferences.displayName(for:),
                                        isBookmarked: { [weak self] path in
                                            guard let self else { return false }
                                            return preferences.isEnabled(.bookmarks) && isBookmarked(path)
                                        },
                                        menu: { [unowned self] entry in VaultEntryMenu(entry: entry, workspace: self, requestCreation: requestCreation,
                                                                                      undoIsVisible: libraryShowsUndo) },
                                        accessibilityActions: { [weak self] entry in
                                            guard let self else { return [] }
                                            return entryActions(for: entry).map { action in
                                                LibraryEntryAction(action: action, title: action.title(otherSideTitle: openOnOtherSideTitle),
                                                                   perform: { [weak self] in
                                                                       self?.perform(action, on: entry.path, fromFileList: libraryShowsUndo)
                                                                   })
                                            }
                                        },
                                        fileLocation: { [weak self] path in
                                            guard let root = self?.folderAccess?.root else { return nil }
                                            return try? path.url(in: root) // A path outside the vault has no location to share.
                                        },
                                        saveEdits: { [weak self] path in await self?.saveEditsBeforeLeaving(of: [path]) })
    }

    /// Pictures of the vault whose name matches `query`, from the index; the newest ones for an
    /// empty query. A failed search finds none.
    func vaultPictures(matching query: String) async -> [VaultPath] {
        // The files opened lately hold hardly ever a picture, so the page was nearly always empty.
        guard !query.isEmpty else { return await newestPictures(limit: Self.pictureMatchLimit).files }
        guard let index else { return [] }
        // Only pictures are ranked, so notes that match the query better cannot push them out of the limit.
        let search = { try await index.quickSwitcherMatches(for: query, limit: Self.pictureMatchLimit, onlyFileExtensions: DocumentKind.imageFileExtensions) }
        let matches = (try? await search()) ?? [] // A failed search finds none.
        var seenPaths: Set<VaultPath> = []
        return matches.map(\.path).filter { path in seenPaths.insert(path).inserted }
    }

    private static let pictureMatchLimit = 200

    /// Takes a drop on the library, a folder tile or the back button: vault items move into the
    /// folder through `move(_:into:)` (the file tree's own moves) and files from other apps are
    /// copied in through `importFiles`, which removes the staged copies when it has no more use for them.
    /// - Parameter webPicture: The picture of a web page the drag carries (`LibraryDropReader.draggedWebPicture()`).
    func receiveDrop(_ providers: [NSItemProvider], into folder: VaultPath, webPicture: Task<[DroppedFile], Never>? = nil) -> Bool {
        guard LibraryDropReader.canRead(providers) else { return false }
        Task {
            let sources = await LibraryDropReader.read(providers, vaultRoot: folderAccess?.root, webPicture: webPicture)
            guard !sources.isEmpty else {
                errorMessage = "The dropped files could not be read, so nothing was added."
                return
            }
            let plan = LibraryDropPlan.make(from: sources, into: folder)
            // One move of all of them, so one Undo puts them all back, as for a drop on the file tree.
            if !plan.movedPaths.isEmpty { await move(plan.movedPaths, into: folder) }
            guard !plan.droppedFiles.isEmpty else { return }
            let batch = DroppedFileBatch(files: plan.droppedFiles)
            await importFiles(from: batch.locations, into: folder, stagedCopies: batch)
        }
        return true
    }

    /// `receiveDrop(_:into:webPicture:)` for the drag let go on a view now, whose own pasteboard gives a web page's picture.
    func receiveDrag(_ providers: [NSItemProvider], into folder: VaultPath) -> Bool {
        receiveDrop(providers, into: folder, webPicture: LibraryDropReader.draggedWebPicture())
    }

    /// The file list's and the library's sort order, Obsidian's "Sort order" setting.
    func setFileSortOrder(_ sortOrder: FileSortOrder) {
        Task {
            // Changed in the settings as they are when they are written: the vault's file may be read before this runs.
            var settings = vaultSettings
            settings.fileSortOrder = sortOrder
            await updateVaultSettings(settings)
        }
    }
}
