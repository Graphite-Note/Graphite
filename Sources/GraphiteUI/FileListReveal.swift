/**
 * File: FileListReveal.swift
 * --------------------------
 * Layer: UI
 * Description: Scrolls the file list to a file once its row is in the list, and on a phone once more when the list has
 *              come to rest in front of the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import GraphiteCore
import SwiftUI

/// Brings a file's row on screen: after "Reveal in Sidebar", and on a phone as the list comes back from a note. The folders
/// above a file without a row are listed first (`WorkspaceModel.listFoldersInFileTree`), then the row is scrolled to once.
/// Until 2026-12-22 the list was scrolled ten times, 100 ms apart, whether the row was there or not: each time laid the list
/// out again, about a third of the main thread's time in the slide that opens a note, the list was pulled back from a person
/// who scrolled meanwhile, and a file in a folder far down the list, whose row had never been on screen, was not reached.
/// The Mac's outline view shows the file itself (`MacFileTree`).
struct FileListReveal: ViewModifier {
    let contents: FileTreeContents
    let areFoldersOpen: @MainActor (VaultPath) -> Bool
    /// Lists the folders above a file for the list; false when the file is not there.
    let listFoldersAbove: @MainActor (VaultPath) async -> Bool
    let scrollProxy: ScrollViewProxy
    /// Scrolls only as far as the row needs to be seen, and not at all when it is; else the row is put in the middle.
    let scrollsOnlyOffScreenRow: Bool
    /// Whether the list is on screen, not behind a phone's note: a note opened from it covers it, so its row can wait.
    let isListShown: Bool
    /// On a phone the list slides back to the front with no bars over it yet: the file is kept until the slide has ended and
    /// scrolled to again there, so the row does not come out under a bar.
    let slidesToFront: Bool
    @Binding var fileToReveal: VaultPath?
    /// Whether the list rests in front, no slide on its way: a file asked for then is scrolled to and done.
    @State private var isListAtRest = false

    /// A file asked for while a phone's list is behind the note is looked for once the list comes forward.
    private struct Request: Equatable {
        let path: VaultPath?
        let isListShown: Bool
    }

    func body(content: Content) -> some View {
        #if os(macOS)
        content
        #else
        content
            .task(id: Request(path: fileToReveal, isListShown: isListShown)) {
                guard let path = fileToReveal, isListShown else { return }
                guard await bringsRow(of: path) else {
                    if !Task.isCancelled { fileToReveal = nil }
                    return
                }
                scroll(to: path)
                // A row listed just now is in the list after its next update.
                DispatchQueue.main.async {
                    guard fileToReveal == path else { return }
                    scroll(to: path)
                    if !slidesToFront || isListAtRest { fileToReveal = nil }
                }
            }
            .onAppear { isListAtRest = isListShown }
            .onChange(of: isListShown) { if !isListShown { isListAtRest = false } }
            .onChange(of: contents.listArrivalCount) {
                isListAtRest = true
                // A file whose folders are still being listed is scrolled to when its row comes.
                guard let path = fileToReveal, contents.isShown(path) else { return }
                scroll(to: path)
                fileToReveal = nil
            }
        #endif
    }

    /// Whether the list has the file's row, its folders listed for it where it had none.
    private func bringsRow(of path: VaultPath) async -> Bool {
        if contents.isShown(path) { return true }
        guard areFoldersOpen(path), await listFoldersAbove(path) else { return false }
        return await contents.hasRow(for: path, areFoldersOpen: areFoldersOpen)
    }

    private func scroll(to path: VaultPath) {
        scrollProxy.scrollTo(path.rawValue, anchor: scrollsOnlyOffScreenRow ? nil : .center)
    }
}
