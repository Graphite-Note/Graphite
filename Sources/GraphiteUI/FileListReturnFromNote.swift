/**
 * File: FileListReturnFromNote.swift
 * ----------------------------------
 * Layer: UI
 * Description: Where a phone's file list is when it comes back from a note: scrolled to the open note, at the bookmarks when
 *              those were asked for, or at the vault's root after Home, its first row at the top or the library at the root
 *              folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 01/01/2027
 */

import SwiftUI
import GraphiteCore

/// What the list's return from a note reads of the window: Home's request count (`WorkspaceModel.fileListHomeRequest`),
/// how often the bookmarks above the files were asked for (`WorkspaceModel.showSidebarPanel`), the file open in front, and the
/// identity of the list's first row.
struct FileListReturnState: Equatable {
    let homeRequest: Int
    let bookmarksRequest: Int
    let selection: VaultPath?
    let firstRowIdentifier: String?
}

extension WorkspaceModel {
    /// - Parameter listsBookmarks: Whether the bookmarks' heading is the list's first row (`FileListPhoneBookmarks`).
    func fileListReturnState(bookmarksRequest: Int, listsBookmarks: Bool) -> FileListReturnState {
        let firstFileRowIdentifier = fileTreeContents.shownRows.first?.entry.path.rawValue
        return FileListReturnState(homeRequest: fileListHomeRequest, bookmarksRequest: bookmarksRequest, selection: selection,
                                   firstRowIdentifier: listsBookmarks ? SidebarPanel.bookmarksHeadingRowIdentifier : firstFileRowIdentifier)
    }
}

/// A phone's file list coming back from a note. Back to it by the system's ways (a search, a tag, Reveal), it shows the
/// open note's row (`revealOpenNote`). After the phone's Home (`WorkspaceModel.showVaultRootForPhoneHome`, which also
/// chose the files and cleared the search and any plugin's view) it shows the vault's root instead: the library at
/// the root folder at once, or the list's first row at the top: at once, while the note still covers the list, and again once
/// the note it left has closed, which happens when the stack's way back to the list has ended (`CompactFileListReveal`).
/// Until then the list has no bars over it, and its first rows lie under them (seen in the simulator, 2026-12-04). A finger
/// that scrolls the list before that has it from then on: the list was taken back to its top from under it (HUNT-2162).
struct FileListReturnFromNote: ViewModifier {
    let state: FileListReturnState
    let contents: FileTreeContents
    let isListInFront: Bool
    /// The library while it takes the list's place, nil otherwise.
    let libraryShown: LibraryModel?
    let scrollProxy: ScrollViewProxy
    /// The row the list is scrolling to (`VaultSidebar`'s reveal), which Home cancels: a reveal of a note opened while
    /// the list was behind it went on once the list was back and took it from its top (seen in the simulator,
    /// 2026-12-04).
    @Binding var fileToReveal: FileToReveal?
    let revealOpenNote: () -> Void
    /// The last Home request shown; a request made before the list existed is not shown again.
    @State private var shownHomeRequest: Int
    /// The last request for the bookmarks shown.
    @State private var shownBookmarksRequest: Int

    init(state: FileListReturnState, contents: FileTreeContents, isListInFront: Bool, scrollProxy: ScrollViewProxy,
         libraryShown: LibraryModel?, fileToReveal: Binding<FileToReveal?>, revealOpenNote: @escaping () -> Void) {
        self.state = state
        self.contents = contents
        self.isListInFront = isListInFront
        self.libraryShown = libraryShown
        self.scrollProxy = scrollProxy
        _fileToReveal = fileToReveal
        self.revealOpenNote = revealOpenNote
        _shownHomeRequest = State(initialValue: state.homeRequest)
        _shownBookmarksRequest = State(initialValue: state.bookmarksRequest)
    }

    /// Home was asked for and not shown yet. The request and the list coming to the front change in the same update,
    /// in either order, so each change asks this rather than which came first.
    private var waitsToShowRoot: Bool { shownHomeRequest != state.homeRequest }

    func body(content: Content) -> some View {
        content
            .onChange(of: state.homeRequest) {
                fileToReveal = nil
                guard let libraryShown else { return scrollToFirstRow() }
                shownHomeRequest = state.homeRequest
                Task { await libraryShown.show(.root, fromItsTop: true) }
            }
            .onChange(of: isListInFront) { _, isInFront in
                if isInFront {
                    if shownBookmarksRequest != state.bookmarksRequest { showBookmarks() } else if !waitsToShowRoot { revealOpenNote() }
                } else {
                    // A note shown again before the one left closed: that Home is over.
                    shownHomeRequest = state.homeRequest
                    contents.listScrolledByFinger(false)
                }
            }
            .onScrollPhaseChange { _, phase in
                contents.listScrolledByFinger([.tracking, .interacting, .decelerating].contains(phase))
                if phase == .interacting, isListInFront { shownHomeRequest = state.homeRequest }
            }
            .onChange(of: state.selection) { _, selection in
                guard waitsToShowRoot, isListInFront, selection == nil else { return }
                shownHomeRequest = state.homeRequest
                scrollToFirstRow()
            }
            // The bookmarks are the list's first rows. Asked for from a note, they show as the list comes to the front.
            .onChange(of: state.bookmarksRequest) { if isListInFront { showBookmarks() } }
    }

    private func showBookmarks() {
        shownBookmarksRequest = state.bookmarksRequest
        fileToReveal = nil
        scrollToFirstRow()
    }

    /// Scrolls the list to its top, and again on the next turn of the main queue, once the list is laid out in front; a
    /// list already at its top does not move. The first row is asked for at the list's bottom edge, a place above the top
    /// the list cannot reach, so the list stops at its top, the first row under the bars over it.
    private func scrollToFirstRow() {
        guard let firstRowIdentifier = state.firstRowIdentifier else { return }
        let scroll = { [scrollProxy] in scrollProxy.scrollTo(firstRowIdentifier, anchor: .bottom) }
        scroll()
        DispatchQueue.main.async(execute: scroll)
    }
}
