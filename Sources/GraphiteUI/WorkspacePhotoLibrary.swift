/**
 * File: WorkspacePhotoLibrary.swift
 * ---------------------------------
 * Layer: UI
 * Description: Save All Images to Photos for a note, every image it embeds, each file once, and Save Image to Photos for
 *              one picture: added to the photo library of the iPhone or the iPad, each under the date it was taken or,
 *              when it records none, its file's date. One save runs at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The device's photo library and the one save to it that may run, shared by every window. A second save started while one
/// runs would add the same images again, so it is refused.
@MainActor
final class PhotoLibrarySaving {
    private let library: any PhotoLibrary
    private var isSaving = false

    init(library: any PhotoLibrary) { self.library = library }

    /// Runs `save` with the library and returns true once it is over; false, running nothing, while another save runs.
    func runAlone(_ save: (any PhotoLibrary) async -> Void) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        await save(library)
        return true
    }
}

/// Save All Images to Photos, declared once (`FR-23`): a note's File submenu on the iPhone and the iPad and the command
/// palette show it from here.
struct SaveNoteImagesCommand {
    static let title = "Save All Images to Photos"
    static let systemImage = "square.and.arrow.down"
    let save: () -> Void

    var paletteCommand: PaletteCommand {
        PaletteCommand(id: "save-images-to-photos", command: .saveImagesToPhotos, systemImage: Self.systemImage, run: save)
    }
}

/// The command as an entry of a note's File submenu.
struct SaveNoteImagesButton: View {
    let command: SaveNoteImagesCommand

    var body: some View {
        Button(SaveNoteImagesCommand.title, menuSymbol: SaveNoteImagesCommand.systemImage, action: command.save)
    }
}

/// Saving to Photos. A note's images are found and resolved as its picture viewer finds them, Core decides which go
/// (`PhotoLibraryPictures`), and `PhotoLibraryPictureSaving` adds them; the vault's files are only read.
extension WorkspaceModel {
    /// Whether this device saves images to the photo library: the iPhone and the iPad, not the Mac.
    var savesImagesToPhotoLibrary: Bool { processServices.photoLibrarySaving != nil }

    /// Save All Images to Photos for `session`'s note; nil on a device that does not save to the photo library.
    func saveNoteImagesCommand(for session: MarkdownSession) -> SaveNoteImagesCommand? {
        guard savesImagesToPhotoLibrary else { return nil }
        return SaveNoteImagesCommand { [weak self] in Task { await self?.saveEmbeddedImagesToPhotoLibrary(from: session) } }
    }

    /// The same command as the palette lists it, in every view of the note: the note is only read.
    func photoLibraryNoteCommands(session: MarkdownSession) -> [PaletteCommand] {
        saveNoteImagesCommand(for: session).map { command in [command.paletteCommand] } ?? []
    }

    /// Save Image to Photos for a picture shown in a note; nil on a device that does not save to the photo library.
    var savePictureToPhotos: ((VaultPath) -> Void)? {
        guard savesImagesToPhotoLibrary else { return nil }
        return { [weak self] path in Task { await self?.savePictureToPhotoLibrary(path) } }
    }

    /// Adds every image `session`'s note embeds to the photo library: each file once, where the note first embeds it,
    /// with the file's own bytes and name, under the date the picture records or else its file's date. Asks for permission
    /// to add at the first save, and only when the note has an image to add. A banner says how many went and what was left
    /// out; an alert names the images that failed. While another save runs, nothing is added and a banner says so.
    func saveEmbeddedImagesToPhotoLibrary(from session: MarkdownSession) async {
        await saveAlone { photoLibrary in
            let noteText = session.text
            let embeds = await Task.detached(priority: .userInitiated) { NotePictureEmbeds.pictures(inNoteText: noteText) }.value
            var resolvedEmbeds: [VaultPath?] = []
            for embed in embeds {
                resolvedEmbeds.append(await self.resolveLink(embed.target, from: session.path, isWiki: embed.isWiki))
            }
            await self.add(PhotoLibraryPictures.selection(fromResolvedEmbeds: resolvedEmbeds), to: photoLibrary)
        }
    }

    /// Adds the picture at `path` to the photo library, as a note's images are added.
    func savePictureToPhotoLibrary(_ path: VaultPath) async {
        await saveAlone { photoLibrary in
            await self.add(PhotoLibraryPictures.selection(fromResolvedEmbeds: [path]), to: photoLibrary)
        }
    }

    private func saveAlone(_ save: (any PhotoLibrary) async -> Void) async {
        guard let saving = processServices.photoLibrarySaving else { return }
        if await !saving.runAlone(save) { notice = PhotoLibrarySaveWording.alreadySavingNotice }
    }

    private func add(_ selection: PhotoLibraryPictures.Selection, to photoLibrary: any PhotoLibrary) async {
        guard let store else { return }
        guard !selection.picturesToAdd.isEmpty else {
            notice = PhotoLibrarySaveWording.nothingToSaveNotice(for: selection)
            return
        }
        let access = await photoLibrary.requestAddAccess()
        guard access == .granted else {
            errorMessage = PhotoLibrarySaveWording.accessMessage(refusedAs: access)
            return
        }
        notice = PhotoLibrarySaveWording.progressNotice(imageCount: selection.picturesToAdd.count)
        let report = await PhotoLibraryPictureSaving.add(selection, readingWith: { path in
            let pictureData = try await store.read(path, maximumBytes: PhotoLibraryPictures.maximumPictureBytes).data
            let entry = await store.entries(at: [path])[path] ?? nil // Gone since it was read: no date, Photos uses the save's.
            return PhotoLibraryPictureFile(pictureData: pictureData, fileDate: entry.flatMap(PhotoLibraryPictures.fileDate(of:)))
        }, to: photoLibrary)
        notice = PhotoLibrarySaveWording.notice(for: report)
        if let failureMessage = PhotoLibrarySaveWording.failureMessage(for: report) { errorMessage = failureMessage }
    }
}
