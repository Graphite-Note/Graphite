/**
 * File: StartsAfreshWithVault.swift
 * ---------------------------------
 * Layer: UI
 * Description: Makes the documents of a window anew when its vault changes, while the column they are in stays the same view.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI

/// Nothing a document view holds carries over to another vault.
struct StartsAfreshWithVault: ViewModifier {
    let vaultIdentifier: UUID?

    func body(content: Content) -> some View {
        #if os(macOS)
        // The stack stays when its content is replaced. With the identity on the column's own content, the toolbar kept the
        // controls of every vault left beside those of the vault shown, once a command had been run from the palette.
        ZStack { content.id(vaultIdentifier) }
        #else
        content.id(vaultIdentifier)
        #endif
    }
}
