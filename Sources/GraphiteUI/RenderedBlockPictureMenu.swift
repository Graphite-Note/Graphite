/**
 * File: RenderedBlockPictureMenu.swift
 * ------------------------------------
 * Layer: UI
 * Description: Puts the commands of a picture inside a Live Preview table or callout ("Zoom In", "Open in New
 *              Tab", the other side) first in the block's menu when the menu opens on the picture, what takes the picture
 *              away last, and on the iPhone and the iPad lifts only that picture under the menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Where the pictures of one rendered block are drawn, kept out of the view's state: only
/// the menu reads them, when it opens.
@MainActor
final class RenderedBlockPictures {
    var frames: [ZoomablePictureFrame] = []
    /// The room each picture of a line has in it, also while it is still loading or when its file is missing, which `frames`
    /// leaves out (`PictureRoom`).
    var rooms: [CGRect] = []

    /// Where each of the `count` pictures of a line stands: the pictures drawn, or the rooms while one of them is not drawn, as
    /// the frames then say nothing about which picture is which; nil when neither tells.
    func framesOfLine(pictureCount count: Int) -> [CGRect]? {
        if frames.count == count { return frames.map(\.frame) }
        return rooms.count == count ? rooms : nil
    }

    /// The picture drawn at `point`, in the block's coordinates; the last drawn wins where
    /// two overlap, as it is the one on top.
    func picture(at point: CGPoint) -> ZoomablePictureFrame? {
        pictureIndex(at: point).map { index in frames[index] }
    }

    func pictureIndex(at point: CGPoint) -> Int? {
        frames.lastIndex { picture in picture.frame.contains(point) }
    }
}

/// Tells the block the room a picture of a line has, whether the picture is there yet or not: the cursor beside the pictures
/// needs a place for each of them.
struct PictureRoom: ViewModifier {
    @Environment(\.renderedBlockMenuContext) private var menuContext

    func body(content: Content) -> some View {
        content.background {
            if menuContext != nil {
                GeometryReader { geometry in
                    Color.clear.preference(key: Key.self, value: [geometry.frame(in: .named(LivePreviewTableEditor.blockCoordinateSpaceName))])
                }
            }
        }
    }

    enum Key: PreferenceKey {
        static let defaultValue: [CGRect] = []
        static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
    }
}

/// A rendered block's menu (a long press on the iPad, a secondary click on the Mac) opened
/// on one of its pictures starts with that picture's commands. Each picture inside the
/// block's text reports where it is drawn (`InlinePictureView`), and so does a picture that
/// is the block (`EmbeddedImageView`); a block without pictures adds nothing.
struct RenderedBlockPictureMenu: ViewModifier {
    /// Where in the note the picture drawn at an index is embedded, given the names of all the pictures drawn; nil for one
    /// the note does not write in this block.
    var embedLocation: @MainActor (_ index: Int, _ drawnFileNames: [String]) -> Int? = { _, _ in nil }
    @Environment(\.renderedBlockMenuContext) private var menuContext
    @Environment(\.readingImageActions) private var imageActions
    @State private var pictures = RenderedBlockPictures()

    func body(content: Content) -> some View {
        content
            // Kept while the view updates, not in `onPreferenceChange`: SwiftUI drops that action when the value changes several
            // times in one frame, as it does when a row's photos load together, and never runs it for the last value (HUNT-2025).
            .backgroundPreferenceValue(ZoomablePictureFrame.Key.self) { frames in
                let _ = pictures.frames = frames
                Color.clear
            }
            .backgroundPreferenceValue(PictureRoom.Key.self) { rooms in
                let _ = pictures.rooms = rooms
                Color.clear
            }
            .onChange(of: imageActions, initial: true) { _, newActions in install(newActions) }
    }

    private func install(_ actions: ReadingImageActions?) {
        guard let menuContext else { return }
        menuContext.drawnPictures = pictures
        guard let actions else {
            menuContext.pictureItemsAtPoint = nil
            menuContext.removalItemsAtPoint = nil
            return
        }
        menuContext.pictureItemsAtPoint = { [pictures] point in
            guard let picture = pictures.picture(at: point) else { return [] }
            return actions.blockMenuItems(for: picture)
        }
        menuContext.removalItemsAtPoint = actions.removal.map { removal in { [pictures, embedLocation] point in
            guard let index = pictures.pictureIndex(at: point),
                  let location = embedLocation(index, pictures.frames.map(\.path.name)) else { return [] }
            return removal.menuItems(for: pictures.frames[index].path, embeddedAt: location)
        } }
    }
}

#if canImport(UIKit)
import UIKit

extension RenderedBlockEditSourceMenu {
    /// The menu's preview: the picture pressed (`UIContextMenuInteractionDelegate`, declared with the menu).
    @objc func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                      previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        pressedPicturePreview(in: interaction.view, for: configuration)
    }

    @objc func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                      previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        pressedPicturePreview(in: interaction.view, for: configuration)
    }

    /// The picture a menu was opened on, lifted alone under the menu, as Photos lifts one photo of its grid; nil, which
    /// lifts the block's whole view, when the press was on no picture or the picture fills the view. A row of seven
    /// photos, which the iPhone draws one under another, was lifted whole, 1,700 points shrunk to fit, with the menu
    /// far from the photo pressed.
    func pressedPicturePreview(in view: UIView?, for configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let view, view.window != nil, let location = (configuration.identifier as? NSValue)?.cgPointValue,
              let picture = context.drawnPictures?.picture(at: location)?.frame,
              picture.width < view.bounds.width - 1 || picture.height < view.bounds.height - 1 else { return nil }
        // A copy of the picture is lifted: the system hides the view it lifts while the menu shows, which would hide the
        // row's other pictures.
        guard let copy = LiftedPictureImage.liftedView(of: picture, in: view) else { return nil }
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: copy.bounds, cornerRadius: 6)
        let target = UIPreviewTarget(container: view, center: CGPoint(x: picture.midX, y: picture.midY))
        return UITargetedPreview(view: copy, parameters: parameters, target: target)
    }
}
#endif
