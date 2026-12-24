/**
 * File: FileListReturnFromNote.swift
 * ----------------------------------
 * Layer: UI
 * Description: Where a phone's file list is when it comes back from a note: scrolled to the open note, or at the
 *              vault's root after Home, its first row at the top or the library at the root folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the list's return from a note reads of the window: Home's request count (`WorkspaceModel.fileListHomeRequest`),
/// the file open in front, and the list's first row.
struct FileListReturnState: Equatable {
    let homeRequest: Int
    let selection: VaultPath?
    let firstRow: VaultPath?
}

extension WorkspaceModel {
    var fileListReturnState: FileListReturnState {
        FileListReturnState(homeRequest: fileListHomeRequest, selection: selection, firstRow: fileTreeContents.shownRows.first?.entry.path)
    }
}

/// A phone's file list coming back from a note. Back to it by the system's ways (a search, a tag, Reveal), it shows the
/// open note's row (`revealOpenNote`). After the phone's Home (`WorkspaceModel.showVaultRootForPhoneHome`, which also
/// chose the Files tab and cleared the search and any plugin's view) it shows the vault's root instead: the library at
/// the root folder at once, or the list's first row at the top once the note it left has closed, which happens when the
/// stack's way back to the list has ended (`CompactFileListReveal`). Scrolled sooner, while the list was still behind
/// the note, the list had no bars over it yet and its first rows came out under them (seen in the simulator,
/// 2026-12-04).
struct FileListReturnFromNote: ViewModifier {
    let state: FileListReturnState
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

    init(state: FileListReturnState, isListInFront: Bool, scrollProxy: ScrollViewProxy, libraryShown: LibraryModel?,
         fileToReveal: Binding<FileToReveal?>, revealOpenNote: @escaping () -> Void) {
        self.state = state
        self.isListInFront = isListInFront
        self.libraryShown = libraryShown
        self.scrollProxy = scrollProxy
        _fileToReveal = fileToReveal
        self.revealOpenNote = revealOpenNote
        _shownHomeRequest = State(initialValue: state.homeRequest)
    }

    /// Home was asked for and not shown yet. The request and the list coming to the front change in the same update,
    /// in either order, so each change asks this rather than which came first.
    private var waitsToShowRoot: Bool { shownHomeRequest != state.homeRequest }

    func body(content: Content) -> some View {
        content
            .onChange(of: state.homeRequest) {
                fileToReveal = nil
                guard let libraryShown else { return }
                shownHomeRequest = state.homeRequest
                Task { await libraryShown.show(.root) }
            }
            .onChange(of: isListInFront) { _, isInFront in
                if isInFront {
                    if !waitsToShowRoot { revealOpenNote() }
                } else {
                    // A note shown again before the one left closed: that Home is over.
                    shownHomeRequest = state.homeRequest
                }
            }
            .onChange(of: state.selection) { _, selection in
                guard waitsToShowRoot, isListInFront, selection == nil else { return }
                shownHomeRequest = state.homeRequest
                scrollToFirstRow()
            }
    }

    /// Scrolls the list to its top, and again on the next turn of the main queue, once the list is laid out in front; a
    /// list already at its top does not move. The first row is asked for at the list's bottom edge, a place above the top
    /// the list cannot reach, so the list stops at its top, the first row under the bars over it.
    private func scrollToFirstRow() {
        guard let firstRow = state.firstRow else { return }
        let scroll = { [scrollProxy] in scrollProxy.scrollTo(firstRow.rawValue, anchor: .bottom) }
        scroll()
        DispatchQueue.main.async(execute: scroll)
    }
}
