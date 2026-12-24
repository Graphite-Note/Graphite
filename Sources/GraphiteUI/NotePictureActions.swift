/**
 * File: NotePictureActions.swift
 * ------------------------------
 * Layer: UI
 * Description: What a note's pictures and videos do in its pane: open in the viewer, be drawn on, open in the drawing editor.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the pictures and videos of a note do when they are chosen, in the editor and in the reading view.
struct NotePictureActions {
    /// Zooms into an image over the window, remembering its note so the zoom can offer to draw on it.
    let viewImage: (VaultPath) -> Void
    /// Shows a video full screen in the phone's and the iPad's picture viewer, among the note's pictures and videos,
    /// playing in its embed's player; nil on the Mac, where a video full screen has a window of its own.
    let viewVideo: ((VaultPath, EmbeddedMediaPlayback) -> Void)?
    /// Opens the drawing editor over an image of this note; the note then shows the drawing. Nil where drawings are off or
    /// cannot be made.
    let drawOnImage: ((VaultPath) -> Void)?
    /// Opens a drawing in the editor, where the platform and preferences allow it.
    let editDrawing: ((VaultPath) -> Void)?
}

extension WorkspaceModel {
    func pictureActions(for session: MarkdownSession) -> NotePictureActions {
        let showsVideos = PictureViewerKind.shown(on: SettingsDevice.current) == .gallery
        var drawOnImage: ((VaultPath) -> Void)?, editDrawing: ((VaultPath) -> Void)?
        #if canImport(UIKit)
        if preferences.isEnabled(.drawings) {
            drawOnImage = { path in Task { await self.beginDrawingOnImage(at: path, fromNote: session.path) } }
            editDrawing = { path in Task { await self.beginEditingDrawing(at: path) } }
        }
        #endif
        return NotePictureActions(
            viewImage: { path in self.showInViewer(path, playback: nil, of: session) },
            viewVideo: showsVideos ? { path, playback in self.showInViewer(path, playback: playback, of: session) } : nil,
            drawOnImage: drawOnImage, editDrawing: editDrawing)
    }

    /// Opens the viewer on a picture or a video of the note, with the note's other pictures and videos; a video opened from
    /// its embed comes with the embed's player, so it plays on from where it was.
    private func showInViewer(_ path: VaultPath, playback: EmbeddedMediaPlayback?, of session: MarkdownSession) {
        viewedImageNote = session.path
        let gallery = PictureGallery.forNote(
            session, opening: path, root: folderAccess?.root, calloutFolds: calloutFolds,
            resolve: { [weak self, notePath = session.path] target, isWiki in await self?.resolveLink(target, from: notePath, isWiki: isWiki) },
            showPicture: { [weak self] shownPath in self?.viewedPicture?.turn(to: shownPath) })
        gallery?.mediaPlayers = session.mediaPlayers
        #if canImport(UIKit)
        gallery?.openedPlayback = playback
        gallery?.videoDownloads = videoDownloads
        #endif
        withAnimation(GraphiteMotion.animation(for: .surface)) { viewedPicture = ViewedPicture(path: path, gallery: gallery) }
    }
}
