/**
 * File: CanvasCardEnvironment.swift
 * ---------------------------------
 * Layer: UI
 * Description: What the cards of a canvas are shown with and what they can do, compared by what a card shows, so an update
 *              of the canvas's tab leaves the cards alone that show the same.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// What the cards of a canvas need from the app to show notes, images and links.
struct CanvasCardEnvironment {
    let canvasPath: VaultPath
    let root: URL
    let index: VaultIndex
    /// How Markdown in cards reads, as in reading view.
    let configuration: ReadingConfiguration
    let renderCache: CanvasCardRenderCache
    /// Follows a link written in the file `source`: the canvas for a text card, the note
    /// for a note card.
    let follow: (_ target: String, _ isWiki: Bool, _ source: VaultPath) -> Void
    let open: (VaultPath) -> Void
    let openPDF: (VaultPath, Int) -> Void
    let baseContext: BaseEmbedContext?
    let imageActions: ReadingImageActions?
    /// The vault's plugins, which may draw a base's views in a card.
    var pluginHost: CommunityPluginHost? = nil
    /// Set while plugins are off, so a base in a card offers to turn them on.
    var pluginsTurnOnOffer: CommunityPluginsTurnOnOffer? = nil
    /// What a file card's right-click menu does besides Open: other places to open it, Reveal in Sidebar, its bookmark.
    var fileMenuActions: ((VaultPath) -> ListedFileMenuActions)? = nil
    /// The tab the canvas is open in, on whose side of the split the actions above open files.
    var tabID: UUID? = nil
}

/// An update of the window or of the canvas's tab makes the environment again, with new closures each time. SwiftUI
/// compares it with `==`, so the cards are evaluated again only when something they show changed: all forty of a board
/// were made three more times when another file opened in its tab, 100 ms and more for a board about to go.
/// The closures are left out: they hold nothing but the workspace and the tab, and ask those when they run. A value that
/// is added here and that a card shows, or that a closure keeps, belongs in the comparison.
extension CanvasCardEnvironment: Equatable {
    static func == (leftEnvironment: CanvasCardEnvironment, rightEnvironment: CanvasCardEnvironment) -> Bool {
        leftEnvironment.canvasPath == rightEnvironment.canvasPath && leftEnvironment.tabID == rightEnvironment.tabID
            && leftEnvironment.root == rightEnvironment.root && leftEnvironment.index === rightEnvironment.index
            && leftEnvironment.renderCache === rightEnvironment.renderCache
            && leftEnvironment.pluginHost === rightEnvironment.pluginHost
            && (leftEnvironment.pluginsTurnOnOffer == nil) == (rightEnvironment.pluginsTurnOnOffer == nil)
            && (leftEnvironment.fileMenuActions == nil) == (rightEnvironment.fileMenuActions == nil)
            && leftEnvironment.imageActions == rightEnvironment.imageActions
            && leftEnvironment.configuration == rightEnvironment.configuration
            && showSameBases(leftEnvironment.baseContext, rightEnvironment.baseContext)
    }

    /// Whether bases on the cards read the same files the same way with either context.
    private static func showSameBases(_ leftContext: BaseEmbedContext?, _ rightContext: BaseEmbedContext?) -> Bool {
        guard let leftContext, let rightContext else { return leftContext == nil && rightContext == nil }
        return leftContext.store === rightContext.store && leftContext.index === rightContext.index
            && leftContext.modelCache === rightContext.modelCache && leftContext.embeddingNote == rightContext.embeddingNote
            && leftContext.contentVersion == rightContext.contentVersion && leftContext.isIndexComplete == rightContext.isIndexComplete
            && (leftContext.noteServices == nil) == (rightContext.noteServices == nil)
            && leftContext.noteServices?.newNoteLocation == rightContext.noteServices?.newNoteLocation
            && leftContext.noteServices?.propertyTypesVersion == rightContext.noteServices?.propertyTypesVersion
    }
}
