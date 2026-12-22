/**
 * File: NoteCoverPicking.swift
 * ----------------------------
 * Layer: UI
 * Description: The pickers a note's cover is chosen in: the system's photo picker and Files, and the vault's own
 *              picture picker. The picture chosen becomes the note's `banner` (`WorkspaceNoteCover`).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import GraphiteCore

/// What the cover pickers hand a chosen picture to.
struct NoteCoverDestination {
    /// Pictures of the vault whose name matches the text typed, the recent ones for no text.
    let findVaultPictures: (String) async -> [VaultPath]
    /// Saves a photo's bytes, with the file extension given, as the note's cover.
    let savePicture: (Data, String) async -> Void
    /// Copies a file chosen in Files into the vault as the note's cover.
    let importPicture: (URL) async -> Void
    /// Makes a picture of the vault the note's cover.
    let useVaultPicture: (VaultPath) -> Void
    let report: (any Error) -> Void
}

/// Shows the picker of `source` while it is set. Put on a view of its own, so its photo picker and file importer do not
/// meet the note's own (Photos and Attach) on one view, where SwiftUI shows only one of them.
struct NoteCoverPicking: ViewModifier {
    @Binding var source: NoteCoverSource?
    let destination: NoteCoverDestination
    @State private var pickedPhoto: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photoPickerWhenAsked(source == .photos) { place in
                place.photosPicker(isPresented: isPresenting(.photos), selection: $pickedPhoto, matching: .images, preferredItemEncoding: .compatible)
            }
            .fileImporter(isPresented: isPresenting(.files), allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let location): Task { await destination.importPicture(location) }
                case .failure(let error): destination.report(error)
                }
            }
            .sheet(isPresented: isPresenting(.vault)) {
                VaultPicturePicker(findPictures: destination.findVaultPictures, choose: destination.useVaultPicture)
            }
            .onChange(of: pickedPhoto) { _, photo in
                guard let photo else { return }
                pickedPhoto = nil
                Task { await saveCover(from: photo) }
            }
    }

    private func isPresenting(_ presentedSource: NoteCoverSource) -> Binding<Bool> {
        Binding(get: { source == presentedSource }, set: { isPresented in if !isPresented, source == presentedSource { source = nil } })
    }

    /// Photos arrive as JPEG, PNG or GIF: the picker's compatible encoding turns HEIC into JPEG, which Obsidian shows.
    private func saveCover(from photo: PhotosPickerItem) async {
        do {
            guard let data = try await photo.loadTransferable(type: Data.self) else { return }
            let type = photo.supportedContentTypes.first { type in type.conforms(to: .image) }
            let fileExtension = type.flatMap { type in type == .heic || type == .heif ? "jpg" : type.preferredFilenameExtension } ?? "jpg"
            await destination.savePicture(data, fileExtension == "jpeg" ? "jpg" : fileExtension)
        } catch { destination.report(error) }
    }
}
