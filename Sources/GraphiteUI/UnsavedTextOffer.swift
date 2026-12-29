/**
 * File: UnsavedTextOffer.swift
 * ----------------------------
 * Layer: UI
 * Description: Text a failed save left in drafts, named as its vault opens, with a button that opens the files it belongs to.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import GraphiteCore
import SwiftUI

/// The files of a vault that have text kept for them, none of which is open.
struct UnsavedTextOffer: Equatable {
    /// Files whose text waits in a draft.
    var waitingPaths: [VaultPath]
    /// Copies made of drafts whose files are gone.
    var copyPaths: [VaultPath]

    /// In the order their tabs are to have.
    var paths: [VaultPath] { waitingPaths + copyPaths }

    var message: String {
        let waiting = waitingPaths.isEmpty ? nil : "Graphite is keeping what you last typed in " + WorkspaceModel.quotedList(waitingPaths.map(\.name))
            + ", which could not be saved then. It is back once you open the \(waitingPaths.count == 1 ? "file" : "files")."
        return [waiting, copyPaths.isEmpty ? nil : copiesSentence].compactMap(\.self).joined(separator: " ")
    }

    var copiesSentence: String {
        "Text that could not be saved is in " + WorkspaceModel.quotedList(copyPaths.map(\.name))
            + ", since the \(copyPaths.count == 1 ? "file it belonged to is" : "files it belonged to are") gone."
    }
}

extension WorkspaceModel {
    /// The offer once nothing else is told.
    var unsavedTextOfferToShow: UnsavedTextOffer? { errorMessage == nil && recordingRecoveryOffers.current == nil ? unsavedTextOffer : nil }

    /// A file opened on another way, as from a link, needs no offer: its text is back in it.
    func leaveOutOfUnsavedTextOffer(_ path: VaultPath) {
        unsavedTextOffer?.waitingPaths.removeAll { waitingPath in waitingPath == path }
        if unsavedTextOffer?.paths.isEmpty == true { unsavedTextOffer = nil }
    }

    /// Opens every file of `offer`, each in a tab of its own with its text back; the first is in front then.
    func openFiles(of offer: UnsavedTextOffer) async {
        keptTextAskedFor.formUnion(offer.paths)
        for path in offer.paths.reversed() { await open(path, placement: layout.activeTab.path == nil ? .currentTab : .newTab) }
        keptTextAskedFor = []
    }
}

/// The offer over the window.
struct UnsavedTextOfferAlert: ViewModifier {
    /// Nil while something else is told in the window, too: of two alerts at once the iPad and the iPhone show one.
    let offer: () -> UnsavedTextOffer?
    let open: (UnsavedTextOffer) -> Void
    let close: () -> Void

    func body(content: Content) -> some View {
        content.alert("Unsaved Text Kept", isPresented: Binding(get: { offer() != nil }, set: { isPresented in if !isPresented { close() } }),
                      presenting: offer()) { offer in
            Button(offer.paths.count == 1 ? "Open" : "Open All") { open(offer) }
            Button("Not Now", role: .cancel) {}
        } message: { offer in
            Text(offer.message)
        }
    }
}
