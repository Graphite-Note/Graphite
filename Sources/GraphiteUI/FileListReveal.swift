/**
 * File: FileListReveal.swift
 * --------------------------
 * Layer: UI
 * Description: Scrolls the file list to a file once the list draws its row, and on a phone once more when the list has
 *              come to rest in front of the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import GraphiteCore
import SwiftUI

/// One request to bring a file's row on screen, equal to no other: the same file asked for again is a new request.
/// Until 2026-12-23 the second one was told from the first by a nil between the two. When both came in one update of the view,
/// it saw the same file as before and the list stayed put (HUNT-1228).
struct FileToReveal: Equatable {
    let path: VaultPath
    private let id = UUID()

    init(path: VaultPath) { self.path = path }
}

/// Brings a file's row on screen: after "Reveal in Sidebar", and on a phone as the list comes back from a note. The folders
/// above a file without a row are listed first (`WorkspaceModel.listFoldersInFileTree`), then the row is scrolled to once.
/// Until 2026-12-22 the list was scrolled ten times, 100 ms apart, whether the row was there or not: each time laid the list
/// out again, about a third of the main thread's time in the slide that opens a note, the list was pulled back from a person
/// who scrolled meanwhile, and a file in a folder far down the list, whose row had never been on screen, was not reached.
/// The list is asked to scroll only after the update that drew the row: a list drops a scroll to a row it has not drawn yet,
/// and until 2026-12-23 it was asked as soon as the row was among `FileTreeContents.shownRows` and once more on the next turn
/// of the main queue, both of which can come before that update, so now and then the list opened the folders and stayed put.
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
    @Binding var fileToReveal: FileToReveal?
    /// Whether the list rests in front, no slide on its way: a file asked for then is scrolled to and done.
    @State private var isListAtRest = false

    /// A file asked for while a phone's list is behind the note is looked for once the list comes forward.
    private struct Request: Equatable {
        let file: FileToReveal?
        let isListShown: Bool
    }

    /// Where the file asked for stands in the list as it is drawn: read in the body, so it changes in the update that draws
    /// the list's rows and not before it.
    private struct DrawnPlace: Equatable {
        let request: Request
        let hasRow: Bool
        let listArrivalCount: Int
    }

    private var request: Request { Request(file: fileToReveal, isListShown: isListShown) }

    private var drawnPlace: DrawnPlace {
        DrawnPlace(request: request, hasRow: fileToReveal.map { file in contents.isShown(file.path) } ?? false, listArrivalCount: contents.listArrivalCount)
    }

    func body(content: Content) -> some View {
        #if os(macOS)
        content
        #else
        content
            .task(id: request) {
                guard let file = fileToReveal, isListShown else { return }
                if await !bringsRow(of: file.path), !Task.isCancelled { fileToReveal = nil }
            }
            .onAppear { isListAtRest = isListShown }
            .onChange(of: drawnPlace) { previousPlace, place in
                if place.listArrivalCount != previousPlace.listArrivalCount {
                    isListAtRest = true
                } else if !place.request.isListShown {
                    isListAtRest = false
                }
                if let file = place.request.file, place.request.isListShown, place.hasRow { scrollToDrawnRow(of: file) }
            }
        #endif
    }

    /// Scrolls on the next turn of the main queue: the row is drawn, and by then the list has laid its new rows out, so the
    /// row comes to the middle rather than to where the rows' estimated heights would have put it.
    private func scrollToDrawnRow(of file: FileToReveal) {
        DispatchQueue.main.async {
            // A file was asked for meanwhile, or Home took the list to its top.
            guard fileToReveal == file else { return }
            scrollProxy.scrollTo(file.path.rawValue, anchor: scrollsOnlyOffScreenRow ? nil : .center)
            if !slidesToFront || isListAtRest { fileToReveal = nil }
        }
    }

    /// Whether the file's row is in the list or on its way there, its folders listed for it where it had none.
    private func bringsRow(of path: VaultPath) async -> Bool {
        if contents.isShown(path) { return true }
        guard areFoldersOpen(path), await listFoldersAbove(path) else { return false }
        return await contents.hasRow(for: path, areFoldersOpen: areFoldersOpen)
    }
}
