/**
 * File: NoteAttachmentImport.swift
 * --------------------------------
 * Layer: UI
 * Description: The system pickers a note takes pictures, videos and files from (Photos, Files, the camera and the
 *              document scanner), each saving what was picked in the vault's attachment folder and embedding it at the
 *              cursor, several at a time in the order they were picked; several photos on the phone on one line, its grid.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

/// The pickers the note's toolbar, its Add menu and its Insert menu open. Photos picks any
/// number of pictures and videos and Files any number of files of any type; each lands as its embed, one
/// after another in the order picked, with a light tap once it is in the note.
struct NoteAttachmentImport: ViewModifier {
    @Binding var noteState: MarkdownPaneNoteState
    /// Saves picked bytes as an attachment of the note, embedded at the cursor; true once saved.
    let saveAttachment: @MainActor (_ data: Data, _ stem: String, _ fileExtension: String) async -> Bool
    /// Copies a picked file into the attachment folder and embeds it at the cursor; true once copied.
    let importFile: @MainActor (URL) async -> Bool
    /// Saves a scan as a PDF attachment, embedded at the cursor.
    let saveScan: @MainActor (ScannedDocumentPDF, Date) async -> Bool
    let reportError: @MainActor (any Error) -> Void
    let reportMessage: @MainActor (String) -> Void
    /// Saves several pictures as attachments of the note, embedded on one line at the cursor (the phone's grid,
    /// `PictureRows`); how many were saved. Nil where each picture goes on a line of its own (the iPad and the Mac).
    var savePictureRow: (@MainActor ([PickedPicture]) async -> Int)? = nil
    /// The time a picked video is named after.
    var currentDate: @MainActor () -> Date = { .now }
    @State private var pickedPhotos: [PhotosPickerItem] = []
    /// Counts the pickings that landed in the note, for the haptic.
    @State private var insertionCount = 0

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $noteState.showsAttachmentPicker, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let locations): Task { await importFiles(locations) }
                case .failure(let error): reportError(error)
                }
            }
            // No limit, and the order picked is kept: they land in that order.
            .photoPickerWhenAsked(noteState.showsPhotoPicker) { place in
                place.photosPicker(isPresented: $noteState.showsPhotoPicker, selection: $pickedPhotos, maxSelectionCount: nil,
                                   selectionBehavior: .ordered, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
            }
            .onChange(of: pickedPhotos) { _, items in
                guard !items.isEmpty else { return }
                pickedPhotos = []
                Task { await insertPickedPhotos(items) }
            }
            #if canImport(UIKit)
            .fullScreenCover(isPresented: $noteState.showsCamera) {
                CameraCapture { image in Task { await insertCameraPhoto(image) } }
                    .ignoresSafeArea()
            }
            #endif
            .modifier(documentScanPresentation)
            .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: insertionCount)
    }

    /// Files picked in Files, copied into the attachment folder in the order picked.
    private func importFiles(_ locations: [URL]) async {
        var importedCount = 0
        for location in locations {
            if await importFile(location) { importedCount += 1 }
        }
        if importedCount > 0 { insertionCount += 1 }
    }

    private func insertPickedPhotos(_ items: [PhotosPickerItem]) async {
        // Several photos on the phone land on one line, its grid; one photo, a pick with a video in it, or elsewhere,
        // each on a line of its own.
        if items.count >= PictureRows.minimumPictureCount, !items.contains(where: \.isVideo), let savePictureRow {
            var pictures: [PickedPicture] = []
            for item in items {
                do {
                    if let picture = try await Self.picture(from: item) { pictures.append(picture) }
                } catch { reportError(error) }
            }
            if await savePictureRow(pictures) > 0 { insertionCount += 1 }
            return
        }
        var insertedCount = 0
        for item in items {
            do {
                if item.isVideo {
                    if try await insertVideo(from: item) { insertedCount += 1 }
                    continue
                }
                guard let picture = try await Self.picture(from: item) else { continue }
                if await saveAttachment(picture.data, picture.stem, picture.fileExtension) { insertedCount += 1 }
            } catch { reportError(error) }
        }
        if insertedCount > 0 { insertionCount += 1 }
    }

    /// Copies a picked video into the attachment folder and embeds it; true once copied. A video is handed over as a
    /// file, never as bytes in memory: it can be several gigabytes.
    private func insertVideo(from item: PhotosPickerItem) async throws -> Bool {
        guard let video = try await item.loadTransferable(type: PickedVideoFile.self) else { return false }
        defer { try? FileManager.default.removeItem(at: video.location.deletingLastPathComponent()) }  // A temporary copy: the system clears it later.
        return await importFile(try video.named(at: currentDate()))
    }

    /// A picked photo's file, named as a pasted image is.
    @MainActor private static func picture(from item: PhotosPickerItem) async throws -> PickedPicture? {
        guard let contents = try await item.pictureFileContents() else { return nil }
        return PickedPicture(data: contents.data, stem: WorkspaceModel.pastedImageStem(), fileExtension: contents.fileExtension)
    }

    /// The scanner that Scan Document asks for; the PDF it makes is saved as the note's
    /// attachment and embedded at the cursor.
    private var documentScanPresentation: NoteDocumentScanPresentation {
        NoteDocumentScanPresentation(isPresented: $noteState.showsDocumentScanner, save: saveScan, report: reportMessage)
    }

    #if canImport(UIKit)
    /// A full-resolution camera photo takes long enough to encode that it is done off the
    /// main thread.
    private func insertCameraPhoto(_ image: UIImage) async {
        let photoData = await Task.detached(priority: .userInitiated) { image.jpegData(compressionQuality: 0.85) }.value
        guard let photoData else {
            reportMessage("The photo could not be saved. Take it again.")
            return
        }
        if await saveAttachment(photoData, CameraCapture.photoStem(), "jpg") { insertionCount += 1 }
    }
    #endif
}

/// A picked video's file, copied to a temporary folder of its own: the system removes the file it offers as soon as it
/// has been received.
struct PickedVideoFile: Transferable {
    let location: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in try PickedVideoFile(copying: received.file) }
    }

    init(copying source: URL) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        location = directory.appending(path: source.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: source, to: location)
        } catch {
            try? FileManager.default.removeItem(at: directory)  // The copy's own error is the one to report; this folder is temporary.
            throw error
        }
    }

    /// Renames the copy to the name the vault gets ("Video 2026-09-23 22.18.05") and returns where it now is.
    func named(at date: Date) throws -> URL {
        let stem = "Video" + AttachmentResolver().drawingFileStem(createdAt: date).dropFirst("Drawing".count)
        let renamed = location.deletingLastPathComponent().appending(path: stem).appendingPathExtension(location.pathExtension.lowercased())
        try FileManager.default.moveItem(at: location, to: renamed)
        return renamed
    }
}

extension PhotosPickerItem {
    /// Whether the picked item is a video; a Live Photo is a photo.
    var isVideo: Bool { supportedContentTypes.contains { type in type.conforms(to: .movie) } }

    /// The photo's bytes and file extension as the vault keeps it (`PictureFileEncoding`), made off the main thread; nil when
    /// the picker gives none.
    func pictureFileContents() async throws -> (data: Data, fileExtension: String)? {
        guard let photoData = try await loadTransferable(type: Data.self) else { return nil }
        let offeredTypes = supportedContentTypes
        return await Task.detached(priority: .userInitiated) {
            PictureFileEncoding.fileContents(ofPickedPhoto: photoData, offeredTypes: offeredTypes)
        }.value
    }
}
