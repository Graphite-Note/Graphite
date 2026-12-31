/**
 * File: PropertyRowDrop.swift
 * ---------------------------
 * Layer: UI
 * Description: What a property's row takes from a drag: another property, which moves to its place, and pictures and files,
 *              from other apps, the file list or the note itself, which its value links to. A value that takes
 *              none refuses them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers

/// The property a row's dropped pictures and files are for.
struct PropertyRowFileDrop {
    let pick: PropertyPicturePick
    let pictures: PropertyPictureAccess
}

struct PropertyRowDropDelegate: DropDelegate {
    let key: String
    let files: PropertyRowFileDrop?
    @Binding var isTargeted: Bool
    let moveHere: (String) -> Void
    #if os(macOS)
    /// The pasteboard the drag is read from (`EnvironmentValues.dragPasteboard`).
    let dragPasteboard: NSPasteboard.Name
    #else
    @Binding var updateCount: Int
    #endif

    /// Files by their kinds rather than as data, which a selection of text is as well: text dropped on a row goes to the
    /// value's field or the note, as before.
    private static let fileTypes: [UTType] = [.graphiteVaultItem, .graphiteNotePicture, .fileURL, .image, .audiovisualContent, .pdf, .epub, .archive,
                                              .presentation, .spreadsheet]
        + ["docx", "doc", "md"].compactMap { fileExtension in UTType(filenameExtension: fileExtension) }

    static func acceptedTypes(takesFiles: Bool) -> [UTType] {
        takesFiles ? [.graphitePropertyRow] + fileTypes : [.graphitePropertyRow]
    }

    // What the drag carries is not looked at before it is let go: on the Mac its item providers must not be asked for
    // earlier (HUNT-2102, HUNT-2103).

    #if canImport(UIKit)
    /// A drag that one row takes is told to the others it comes over too: a number's row was tinted for a picture, and stayed so.
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: Self.acceptedTypes(takesFiles: files != nil)) }
    #endif

    func dropEntered(info: DropInfo) { target(true) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        #if canImport(UIKit)
        if #unavailable(iOS 27) {
            updateCount += 1
            if !isTargeted { target(true) }
        }
        #endif
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) { target(false) }

    private func target(_ isOver: Bool) {
        withAnimation(GraphiteMotion.animation(for: .control)) { isTargeted = isOver }
    }

    func performDrop(info: DropInfo) -> Bool {
        target(false)
        // On the Mac every item of the drag is handed over, whatever types are asked for.
        let rows = info.itemProviders(for: [.graphitePropertyRow])
        if let row = rows.first(where: { provider in provider.hasItemConformingToTypeIdentifier(UTType.graphitePropertyRow.identifier) }) {
            Task {
                guard let dragged = await PropertyRowDragItem.load(from: row), dragged.key != key else { return }
                moveHere(dragged.key)
            }
            return true
        }
        guard let files else { return false }
        let providers = info.itemProviders(for: Self.fileTypes)
        guard !providers.isEmpty else { return false }
        #if os(macOS)
        let addresses = PDFPageListDropReader.fileAddresses(on: NSPasteboard(name: dragPasteboard))
        let webPicture = MacDroppedFiles.startReadingWebPicture(from: NSPasteboard(name: dragPasteboard))
        #else
        let addresses: [URL] = []
        let webPicture: Task<[DroppedFile], Never>? = nil
        #endif
        Task {
            await PropertyFileReceiving.receive(providers, into: files.pick, pictures: files.pictures, draggedFileAddresses: addresses,
                                                webPicture: webPicture)
        }
        return true
    }
}
