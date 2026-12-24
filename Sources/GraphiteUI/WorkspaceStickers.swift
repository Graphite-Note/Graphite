/**
 * File: WorkspaceStickers.swift
 * -----------------------------
 * Layer: UI
 * Description: The window's part in stickers: the open vault's collection, made again when another vault opens, for the
 *              views inside.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

extension WorkspaceModel {
    /// The open vault's stickers; nil without a vault.
    func makeStickerCollection() -> StickerCollection? {
        guard let store else { return nil }
        let showProblem: (String) -> Void = { [weak self] problem in self?.errorMessage = problem }
        return StickerCollection(store: store, preferences: preferences.stickers, vaultIdentifier: currentVaultIdentifier, showProblem: showProblem,
                                 accentColor: { [weak self] in self?.accentColor ?? .accentColor },
                                 wouldTakeLinks: { [weak self] path in
                                     await self?.wouldTakeLinks(aFileMadeAt: path, in: store) ?? false
                                 }) { [weak self] sticker in
            // Another vault may have opened while the file was written.
            guard let self, self.store === store else { return }
            refreshIndex(for: [sticker])
            await showInListings(sticker)
        }
    }
}

/// Gives the views of a window its vault's stickers. `store` is read here rather than by the window's root view, which
/// then does not draw again for it.
struct StickerLayer: ViewModifier {
    let store: () -> VaultStore?
    let makeStickers: () -> StickerCollection?
    @State private var stickers: StickerCollection?

    func body(content: Content) -> some View {
        content
            .environment(\.stickers, stickers)
            .onChange(of: store().map(ObjectIdentifier.init), initial: true) { stickers = makeStickers() }
    }
}
