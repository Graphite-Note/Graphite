/**
 * File: WorkspacePhotoLibrary.swift
 * ---------------------------------
 * Layer: UI
 * Description: Save All Images to Photos for a note: every image it embeds, each file once, added to the photo library of
 *              the iPhone or the iPad, each under the date it was taken or, when it records none, its file's date.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// Save All Images to Photos. The note's images are found and resolved as its picture viewer finds them, Core decides
/// which go (`PhotoLibraryPictures`), and `PhotoLibraryPictureSaving` adds them; the vault's files are only read.
extension WorkspaceModel {
    /// Whether this device saves a note's images to the photo library: the iPhone and the iPad, not the Mac.
    var savesImagesToPhotoLibrary: Bool { processServices.photoLibrary != nil }

    /// Adds every image `session`'s note embeds to the photo library: each file once, where the note first embeds it,
    /// with the file's own bytes and name, under the date the picture records or else its file's date. Asks for permission
    /// to add at the first save, and only when the note has an image to add. A banner says how many went and what was left
    /// out; an alert names the images that failed.
    func saveEmbeddedImagesToPhotoLibrary(from session: MarkdownSession) async {
        guard let photoLibrary = processServices.photoLibrary, let store else { return }
        let noteText = session.text
        let embeds = await Task.detached(priority: .userInitiated) { NotePictureEmbeds.pictures(inNoteText: noteText) }.value
        var resolvedEmbeds: [VaultPath?] = []
        for embed in embeds {
            resolvedEmbeds.append(await resolveLink(embed.target, from: session.path, isWiki: embed.isWiki))
        }
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: resolvedEmbeds)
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
