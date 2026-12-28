/**
 * File: LiftedPictureImage.swift
 * ------------------------------
 * Layer: UI
 * Description: The image of one picture of a rendered block that is shown under the finger, while its menu is open and
 *              while it is dragged: drawn from the picture's own pixels, not copied from the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Draws one picture of a rendered block for a lift. A copy of the screen came out empty once the system had hidden the
/// block's view, as it does when a drag starts from the block's open menu: a white square, and then nothing, was moved
/// under the finger.
@MainActor
enum LiftedPictureImage {
    /// The picture drawn in `frame` of `view`, `size` large: the pixels it shows, cropped as a square of the phone's grid
    /// crops them, or for a picture that gives none (one inside a sentence) what the view's layers draw there.
    static func image(in frame: CGRect, of view: UIView, size: CGSize) -> UIImage? {
        guard frame.width > 0, frame.height > 0, size.width >= 1, size.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(view.traitCollection.displayScale, 1)
        let picture = RenderedBlockEditSourceMenu.installed(on: view)?.context.drawnPictures?.picture(at: CGPoint(x: frame.midX, y: frame.midY))
        guard let picture, let shownImage = picture.shownImage else {
            let scale = size.width / frame.width
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                context.cgContext.scaleBy(x: scale, y: scale)
                EmbedDropGap.layerImage(of: view, in: frame, scale: format.scale).draw(at: .zero)
            }
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            // A drawing without paper of its own is transparent; it is lifted on white, as it looks in other apps.
            if picture.isEditableDrawing {
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            UIImage(cgImage: shownImage).draw(in: filling(size, with: CGSize(width: shownImage.width, height: shownImage.height)))
        }
    }

    /// Where a picture of `pictureSize` is drawn to fill `size` in its own shape, the parts past two of its edges cut off.
    static func filling(_ size: CGSize, with pictureSize: CGSize) -> CGRect {
        guard pictureSize.width > 0, pictureSize.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = max(size.width / pictureSize.width, size.height / pictureSize.height)
        let drawn = CGSize(width: pictureSize.width * scale, height: pictureSize.height * scale)
        return CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height)
    }

    /// A view of the picture alone, as large as it is drawn, for the system to lift in place of the block's view, which
    /// it would hide with the block's other pictures. Nil for a view outside a window: nothing can be lifted from it or go
    /// back to it, and the system stops the app when told to. Asked after the drawing, which can itself take the view away:
    /// a command chosen on a picture of a table replaces the table, and SwiftUI applies that edit while the layers are drawn.
    static func liftedView(of frame: CGRect, in view: UIView) -> UIView? {
        guard let image = image(in: frame, of: view, size: frame.size), view.window != nil else { return nil }
        let imageView = UIImageView(image: image)
        imageView.frame = CGRect(origin: .zero, size: frame.size)
        return imageView
    }
}
#endif
