/**
 * File: PropertyPicturePicking.swift
 * ----------------------------------
 * Layer: UI
 * Description: Shows a property's picture picker (the iPhone's sheet, and from the property's row a popover on the iPad and
 *              the Mac), and the photo library and Files it opens; what they give is saved and linked in the property.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import GraphiteCore

/// The iPhone's sheet and the system's pickers, put on a view of the note's page that stays: a row of the panel is made
/// again with each change of the note. A view of its own, as SwiftUI shows only one of a view's pickers.
struct PropertyPicturePicking: ViewModifier {
    let pictures: PropertyPictureAccess
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var pickedPhotos: [PhotosPickerItem] = []

    private var request: PropertyPictureRequest { pictures.request }

    func body(content: Content) -> some View {
        content
            .sheet(item: phonePick) { pick in
                PropertyPicturePicker(pick: pick, pictures: pictures).laidOutAsAPanel()
                    .presentationDetents([.large])
                    .onDisappear { pictures.pickerHasClosed() }
            }
            .photoPickerWhenAsked(request.source == .photos) { place in
                // One photo is taken at the tap; several are ticked, and land in the order ticked.
                if request.sourcePick?.takesSeveral == true {
                    place.photosPicker(isPresented: isPresenting(.photos), selection: $pickedPhotos, maxSelectionCount: nil,
                                       selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .compatible)
                } else {
                    place.photosPicker(isPresented: isPresenting(.photos), selection: $pickedPhoto, matching: .images, preferredItemEncoding: .compatible)
                }
            }
            .fileImporter(isPresented: isPresenting(.files), allowedContentTypes: [.image],
                          allowsMultipleSelection: request.sourcePick?.takesSeveral == true) { result in
                switch result {
                case .success(let locations): add(locations.map { location in .file(location) })
                case .failure(let error): pictures.report(error)
                }
            }
            .onChange(of: pickedPhoto) { _, photo in
                guard let photo else { return }
                pickedPhoto = nil
                add([photo])
            }
            .onChange(of: pickedPhotos) { _, photos in
                guard !photos.isEmpty else { return }
                pickedPhotos = []
                add(photos)
            }
    }

    private var phonePick: Binding<PropertyPicturePick?> {
        Binding(get: { SettingsDevice.current == .phone ? request.pick : nil }, set: { pick in if pick == nil { request.close(.nothingChosen) } })
    }

    private func isPresenting(_ source: PropertyPictureRequest.Source) -> Binding<Bool> {
        Binding(get: { request.source == source }, set: { isPresented in if !isPresented, request.source == source { request.closeSource() } })
    }

    private func add(_ files: [PropertyAddedFile]) {
        guard let pick = request.sourcePick else { return }
        Task { await pictures.add(files, pick) }
    }

    private func add(_ photos: [PhotosPickerItem]) {
        guard let pick = request.sourcePick else { return }
        Task {
            var files: [PropertyAddedFile] = []
            for photo in photos {
                do {
                    if let contents = try await photo.pictureFileContents() { files.append(.contents(contents.data, fileExtension: contents.fileExtension)) }
                } catch { pictures.report(error) } // The others are still added.
            }
            await pictures.add(files, pick)
        }
    }
}

/// The iPad's and the Mac's popover, pointing at the value of the property's row.
struct PropertyPicturePopover: ViewModifier {
    let key: String
    let pictures: PropertyPictureAccess?

    /// Under the start of the value, where its picture or Choose Picture is: the value's column is much wider than those.
    private static let anchor = PopoverAttachmentAnchor.point(UnitPoint(x: 0.12, y: 1))

    func body(content: Content) -> some View {
        if let pictures, SettingsDevice.current != .phone {
            content.popover(item: Binding(get: { pictures.request.pick.flatMap { pick in pick.key == key ? pick : nil } },
                                          set: { pick in if pick == nil { pictures.request.close(.nothingChosen) } }),
                            attachmentAnchor: Self.anchor) { pick in
                PropertyPicturePicker(pick: pick, pictures: pictures)
                    .presentationCompactAdaptation(.sheet)
                    .laidOutAsAPanel()
                    .onDisappear { pictures.pickerHasClosed() }
            }
        } else {
            content
        }
    }
}

/// What the vault is asked about a property's name: again once its value is gone.
struct PropertyPictureQuestion: Hashable {
    let key: String
    let isEmpty: Bool
}

/// Stands where an empty value's field is, for a property that holds pictures.
struct PropertyChoosePictureButton: View {
    var takesSeveral = false
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Label(takesSeveral ? "Choose Pictures" : "Choose Picture", systemImage: "photo.badge.plus")
                .foregroundStyle(GraphiteChrome.explanatoryText)
                .frame(minHeight: SettingsDevice.current == .phone ? 44 : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
