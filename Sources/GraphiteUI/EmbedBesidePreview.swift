/**
 * File: EmbedBesidePreview.swift
 * ------------------------------
 * Layer: UI
 * Description: While a picture is dragged in Live Preview on the iPhone and the iPad over the middle of a picture
 *              alone on its line, previews the two side by side: the picture under the finger takes its place in the
 *              pair, and an accent slot with a plus opens where the dragged picture will go.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import UIKit

/// Previews a picture joining another one alone on its line. The other picture's view is never moved or hidden: TextKit
/// places it and the drag finds pictures by its frame. A cover in the note's background colour hides its picture, and a
/// copy of the picture moves to where the line of two will draw it.
@MainActor
final class EmbedBesidePreview {
    /// The room between the two pictures of the preview on the iPad.
    static let spacing: CGFloat = 8

    private final class Shown {
        weak var view: UIView?
        /// The picture's frame in the view and in the text view.
        let pictureInView: CGRect
        let picture: CGRect
        var side: PictureSide
        let cover: UIView
        let copy: UIImageView
        let slot: UIView
        var slotFrame: CGRect = .zero

        init(view: UIView, pictureInView: CGRect, picture: CGRect, side: PictureSide, cover: UIView, copy: UIImageView, slot: UIView) {
            self.view = view
            self.pictureInView = pictureInView
            self.picture = picture
            self.side = side
            self.cover = cover
            self.copy = copy
            self.slot = slot
        }
    }

    private var shown: Shown?
    /// Previews still sliding back, removed at once when the drag ends.
    private var hiding: [Shown] = []

    /// Where the lifted picture would go, in the text view's coordinates; nil while no preview shows.
    var slotFrame: CGRect? { shown?.slotFrame }
    /// Where the picture under the finger is shown, in the text view's coordinates; nil while no preview shows.
    var shownPictureFrame: CGRect? { shown?.copy.frame }

    /// Shows the picture drawn at `pictureInView` in `view` beside the lifted one on `side` (the side the lifted
    /// picture takes), as the line of the two pictures will lay them out: the phone's grid of two squares, or on the
    /// iPad the two side by side at the picture's size, smaller when they do not fit. Returns the lifted picture's place.
    @discardableResult
    func show(picture pictureInView: CGRect, of view: UIView, side: PictureSide, in textView: UITextView, asGrid: Bool) -> CGRect {
        if let shown, shown.view === view, shown.pictureInView == pictureInView {
            if shown.side != side {
                shown.side = side
                place(shown, asGrid: asGrid, animated: true)
            }
            return shown.slotFrame
        }
        hide(animated: true)
        let picture = view.convert(pictureInView, to: textView)
        let cover = UIView(frame: picture.insetBy(dx: -1, dy: -1))
        cover.backgroundColor = Self.backgroundColour(behind: textView)
        let copy = UIImageView(frame: picture)
        copy.image = Self.image(of: view, in: pictureInView, scale: textView.traitCollection.displayScale)
        copy.contentMode = .scaleAspectFill
        copy.clipsToBounds = true
        // The phone's grid rounds its squares; pictures side by side keep their corners.
        copy.layer.cornerRadius = asGrid ? 6 : 0
        let slot = Self.slotView(tint: textView.tintColor)
        for added in [cover, copy, slot] {
            added.isUserInteractionEnabled = false
            textView.addSubview(added)
        }
        let shown = Shown(view: view, pictureInView: pictureInView, picture: picture, side: side, cover: cover, copy: copy, slot: slot)
        self.shown = shown
        place(shown, asGrid: asGrid, animated: false)
        // The slot grows out of the picture's place, and the picture slides into its own.
        let finalCopy = copy.frame
        copy.frame = picture
        slot.alpha = 0
        slot.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        animate {
            copy.frame = finalCopy
            slot.alpha = 1
            slot.transform = .identity
        }
        return shown.slotFrame
    }

    /// Puts the picture back; with `animated` false, at once, as before the note's text changes.
    func hide(animated: Bool) {
        if !animated {
            for earlier in hiding { Self.remove(earlier) }
            hiding = []
        }
        guard let shown else { return }
        self.shown = nil
        // Each preview has views of its own: a hiding one is removed when its animation ends, whatever shows then.
        let finish = { [weak self] in
            Self.remove(shown)
            self?.hiding.removeAll { earlier in earlier === shown }
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return finish() }
        hiding.append(shown)
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            shown.copy.frame = shown.picture
            shown.slot.alpha = 0
            shown.slot.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        } completion: { _ in finish() }
    }

    private static func remove(_ shown: Shown) {
        for added in [shown.cover, shown.copy, shown.slot] { added.removeFromSuperview() }
    }

    private func place(_ shown: Shown, asGrid: Bool, animated: Bool) {
        guard let view = shown.view else { return }
        let container = view.frame.union(shown.picture)
        let layout = Self.layout(of: shown.picture, within: container, side: shown.side, asGrid: asGrid)
        shown.slotFrame = layout.slot
        let changes = {
            shown.copy.frame = layout.picture
            shown.slot.transform = .identity
            shown.slot.frame = layout.slot
        }
        if animated { animate(changes) } else { changes() }
    }

    /// Where the line of two pictures draws `picture` and the picture joining it on `side`, starting at the picture's
    /// top in `container`: the phone's grid of two squares (`PictureGridLayout`), or the two at the picture's size,
    /// scaled down together when they do not fit, moved as little as they can be. The pair is never taller than the
    /// picture: the text under it stays in place while the finger moves, and the preview would cover it.
    static func layout(of picture: CGRect, within container: CGRect, side: PictureSide, asGrid: Bool) -> (picture: CGRect, slot: CGRect) {
        if asGrid {
            let tile = PictureGridLayout.frames(count: 2, width: container.width)[0]
            let length = min(tile.width, picture.height)
            let first = CGRect(x: container.minX, y: picture.minY, width: length, height: length)
            let second = first.offsetBy(dx: length + PictureGridLayout.spacing, dy: 0)
            return side == .right ? (first, second) : (second, first)
        }
        let scale = min(1, (container.width - spacing) / (2 * max(picture.width, 1)))
        let size = CGSize(width: (picture.width * scale).rounded(.down), height: (picture.height * scale).rounded(.down))
        let pairWidth = 2 * size.width + spacing
        let wanted = side == .right ? picture.minX : picture.minX - size.width - spacing
        let left = min(max(wanted, container.minX), max(container.maxX - pairWidth, container.minX))
        let first = CGRect(origin: CGPoint(x: left, y: picture.minY), size: size)
        let second = first.offsetBy(dx: size.width + spacing, dy: 0)
        return side == .right ? (first, second) : (second, first)
    }

    private static func slotView(tint: UIColor) -> UIView {
        let slot = UIView()
        slot.backgroundColor = tint.withAlphaComponent(0.12)
        slot.layer.borderColor = tint.withAlphaComponent(0.85).cgColor
        slot.layer.borderWidth = 2
        slot.layer.cornerRadius = 8
        slot.layer.cornerCurve = .continuous
        let plus = UIImageView(image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)))
        plus.tintColor = tint
        plus.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(plus)
        NSLayoutConstraint.activate([plus.centerXAnchor.constraint(equalTo: slot.centerXAnchor), plus.centerYAnchor.constraint(equalTo: slot.centerYAnchor)])
        return slot
    }

    /// The colour the note is drawn on: the first view from the text view outwards with an opaque background.
    private static func backgroundColour(behind textView: UITextView) -> UIColor {
        sequence(first: textView as UIView, next: \.superview).lazy.compactMap(\.backgroundColor).first { colour in
            colour.resolvedColor(with: textView.traitCollection).cgColor.alpha > 0.9
        } ?? .systemBackground
    }

    /// The part `frame` of what `view` draws. Drawn from its layer: a view the drag has lifted, or one hidden by the
    /// drop gap, draws blank through `drawHierarchy`.
    private static func image(of view: UIView, in frame: CGRect, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(scale, 1)
        let alpha = view.alpha
        view.alpha = 1
        defer { view.alpha = alpha }
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
            context.cgContext.translateBy(x: -frame.minX, y: -frame.minY)
            view.layer.render(in: context.cgContext)
        }
    }

    private func animate(_ changes: @escaping () -> Void) {
        guard !UIAccessibility.isReduceMotionEnabled else { return changes() }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
    }
}
#endif
