/**
 * File: MacBlockDragPicture.swift
 * -------------------------------
 * Layer: UI
 * Description: What the Mac's block handle drags: a translucent picture of the block that follows the pointer while the
 *              block itself dims, and that settles where the block is put down or slides back on Escape, as a dragged
 *              item does in Finder and Notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit

@MainActor
final class MacBlockDragPicture {
    private var picture: NSImageView?
    /// The page's colour over the block where it still is.
    private var veil: NSView?
    /// Where the picture was taken, in the text view's coordinates.
    private var takenAt: CGRect = .zero

    private static let pictureOpacity: CGFloat = 0.75
    private static let veilOpacity: CGFloat = 0.65
    private static let settleSeconds: TimeInterval = 0.15

    var isShown: Bool { picture != nil }
    /// The height of the pictured part of the block.
    var height: CGFloat { takenAt.height }

    /// Pictures the part of the block on screen, `blockFrame` in the text view's coordinates, and dims the block.
    func pickUp(_ blockFrame: CGRect, in textView: NSTextView, pageColor: NSColor) {
        remove()
        let frame = blockFrame.intersection(textView.visibleRect).integral
        guard !frame.isEmpty, let representation = textView.bitmapImageRepForCachingDisplay(in: frame) else { return }
        textView.cacheDisplay(in: frame, to: representation)
        let image = NSImage(size: frame.size)
        image.addRepresentation(representation)
        let veil = NSView(frame: frame)
        veil.wantsLayer = true
        textView.effectiveAppearance.performAsCurrentDrawingAppearance { veil.layer?.backgroundColor = pageColor.withAlphaComponent(Self.veilOpacity).cgColor }
        let picture = NSImageView(frame: frame)
        picture.image = image
        picture.wantsLayer = true
        textView.effectiveAppearance.performAsCurrentDrawingAppearance { picture.layer?.backgroundColor = pageColor.cgColor }
        picture.layer?.cornerRadius = 6
        picture.layer?.cornerCurve = .continuous
        picture.alphaValue = Self.pictureOpacity
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 8
        picture.shadow = shadow
        picture.setAccessibilityElement(false)
        textView.addSubview(veil)
        textView.addSubview(picture)
        self.veil = veil
        self.picture = picture
        takenAt = frame
    }

    /// Moves the picture by as far as the pointer has gone since the press.
    func follow(_ translation: CGSize) {
        picture?.setFrameOrigin(CGPoint(x: takenAt.minX + translation.width, y: takenAt.minY + translation.height))
    }

    /// The block was put down with its top at `top`: the picture goes there and leaves the note to show it.
    func settle(atTop top: CGFloat) {
        leave(for: CGPoint(x: takenAt.minX, y: top), keepsVeil: false)
    }

    /// Nothing moved: the picture goes back to the block.
    func slideBack() {
        leave(for: takenAt.origin, keepsVeil: true)
    }

    func remove() {
        picture?.removeFromSuperview()
        veil?.removeFromSuperview()
        picture = nil
        veil = nil
    }

    private func leave(for origin: CGPoint, keepsVeil: Bool) {
        guard let picture, !GraphiteMotion.isReduced else { return remove() }
        // The veil stays over the block while the picture comes back to it, and goes at once when the text moved.
        let veil = veil
        if !keepsVeil { veil?.removeFromSuperview() }
        self.picture = nil
        self.veil = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.settleSeconds
            picture.animator().setFrameOrigin(origin)
        }, completionHandler: {
            Task { @MainActor in
                picture.removeFromSuperview()
                veil?.removeFromSuperview()
            }
        })
    }
}
#endif
