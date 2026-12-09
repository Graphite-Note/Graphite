/**
 * File: CanvasCardMenu.swift
 * --------------------------
 * Layer: UI
 * Description: A canvas card's right-click menu on the Mac, where the board is looked at: a file card opens where chosen,
 *              a link card opens or copies its address, a text card copies its text, and every card zooms to itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

#if os(macOS)
import SwiftUI
import GraphiteCore

/// The entries of a card's menu, by what the card shows.
struct CanvasCardMenuItems: View {
    let node: CanvasNode
    let session: CanvasSession
    let environment: CanvasCardEnvironment
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch node.content {
        case .file(let path, _):
            if let vaultPath = try? VaultPath(path) { // A path leading outside the vault has no file to open.
                Button("Open", systemImage: "arrow.up.forward.square") { environment.open(vaultPath) }
                if let fileMenuActions = environment.fileMenuActions { FileOpenMenuItems(actions: fileMenuActions(vaultPath)) }
                Divider()
            }
        case .link(let address):
            if let location = CanvasSession.browsableLocation(of: address) {
                Button("Open Link", systemImage: "safari") { openURL(location) }
            }
            Button("Copy Link", systemImage: "doc.on.doc") { Pasteboard.copy(address) }
            Divider()
        case .text(let text):
            Button("Copy Text", systemImage: "doc.on.doc") { Pasteboard.copy(text) }
            Divider()
        case .group, .unknown:
            EmptyView()
        }
        Button("Zoom to Card", systemImage: "arrow.up.left.and.arrow.down.right") { session.zoom(toNodeWithIdentifier: node.id) }
    }
}
#endif
