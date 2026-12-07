/**
 * File: EmbedDropGap.swift
 * ------------------------
 * Layer: UI
 * Description: While an embed is dragged in Live Preview on the iPhone and the iPad, the pictures and other rendered
 *              blocks on each side of the place it would go slide apart, as the rows of a list make room for a
 *              dragged row, so the place reads at a glance; the lifted embed fades where it was.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 07/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Opens a gap at a drop line or bar by sliding apart the rendered blocks' views on each side of it. A view is never
/// moved itself: TextKit places it and the drag finds blocks and pictures by its frame. Two copies of it, each clipped
/// to the part on one side of the line, are shown over it while it is hidden; a gap opened inside a view, between two
/// pictures of a row, splits it there.
@MainActor
final class EmbedDropGap {
    /// How far each side moves away from a drop line between blocks or between the photos of a row drawn one per line.
    static let lineGap: CGFloat = 24
    /// How far each side moves away from a bar beside a picture, where the room beside the pictures is narrow.
    static let barGap: CGFloat = 10
    /// How far from a drop line the edge of a view can be and still count as the view next to it.
    static let neighbourReach: CGFloat = 28

    /// A view shown as two clipped copies moved apart.
    private final class Split {
        weak var view: UIView?
        /// The part before the gap (above a line, left of a bar) and the part after it, each a clipping container
        /// holding a copy of the whole view.
        let before: UIView
        let after: UIView
        /// Where the view is cut, in its own height for a line or width for a bar.
        var cut: CGFloat = 0
        var isLine = true
        /// Counts the changes of the split, so a closing animation that ends after the split was opened again
        /// leaves it.
        var generation = 0

        init(view: UIView, before: UIView, after: UIView) {
            self.view = view
            self.before = before
            self.after = after
        }
    }

    private var splits: [ObjectIdentifier: Split] = [:]
    /// The lifted embed's fade, laid over its view rather than in it, so the image dragged under the finger, drawn
    /// from the view, is not faded; and where it lies in that view.
    private var fade: (cover: UIView, view: UIView, frame: CGRect)?

    /// Opens the gap at `mark`, a drop line (wider than tall) or a bar beside a picture (taller than wide), in
    /// `textView`'s coordinates, moving `views` near it. Views that were moved for an earlier mark and are not near this
    /// one slide back.
    func open(at mark: CGRect, in textView: UITextView, views: [UIView]) {
        let isLine = mark.width >= mark.height
        let gap = isLine ? Self.lineGap : Self.barGap
        let shown = views.filter { view in
            guard view.superview === textView, !view.isHidden, view.bounds.width > 0, view.bounds.height > 0 else { return false }
            return splits[ObjectIdentifier(view)] != nil || view.alpha > 0.01
        }
        let cuts: [(view: UIView, cut: CGFloat)] = if isLine {
            Self.cuts(along: mark.midY, of: shown, within: textView.bounds)
        } else {
            // A bar splits a view of one line of pictures; in a row of several lines its cut would move the lines
            // above and below too, and the bar alone shows the place.
            shown.filter { view in
                view.frame.insetBy(dx: -Self.neighbourReach, dy: 0).intersects(mark) && view.frame.height <= mark.height + 2 * Self.neighbourReach
            }.map { view in (view, mark.midX - view.frame.minX) }
        }
        let moved = Set(cuts.map { cut in ObjectIdentifier(cut.view) })
        for (identifier, split) in splits where !moved.contains(identifier) { close(split, animated: true) }
        for (view, cut) in cuts {
            let split = splits[ObjectIdentifier(view)] ?? makeSplit(of: view, in: textView)
            guard let split else { continue }
            split.generation += 1
            if split.isLine != isLine {
                // From a line to a bar: the whole view, at rest, in the after part of the new direction.
                place(split, of: view, cutAt: 0, isLine: isLine, apart: 0)
            }
            animate {
                self.place(split, of: view, cutAt: cut, isLine: isLine, apart: gap)
            }
        }
    }

    /// The views a drop line at `height` moves, each with where it is cut: a view the line crosses is cut there; below
    /// it, each view that starts within reach of the lowest one moved goes down whole, and above it each that ends
    /// within reach of the highest goes up whole, so photos written one under another open as the rows of a list do.
    /// A line of text between two views ends the run, as does the edge of `visible`.
    static func cuts(along height: CGFloat, of views: [UIView], within visible: CGRect) -> [(view: UIView, cut: CGFloat)] {
        var cuts: [(view: UIView, cut: CGFloat)] = []
        var lowest = height
        var highest = height
        for view in views where view.frame.minY < height && view.frame.maxY > height {
            cuts.append((view, height - view.frame.minY))
            lowest = max(lowest, view.frame.maxY)
            highest = min(highest, view.frame.minY)
        }
        let crossed = Set(cuts.map { cut in ObjectIdentifier(cut.view) })
        let rest = views.filter { view in !crossed.contains(ObjectIdentifier(view)) }
        for view in rest.filter({ view in view.frame.minY >= height }).sorted(by: { above, below in above.frame.minY < below.frame.minY }) {
            guard view.frame.minY <= lowest + neighbourReach, view.frame.minY < visible.maxY else { break }
            cuts.append((view, 0))
            lowest = max(lowest, view.frame.maxY)
        }
        for view in rest.filter({ view in view.frame.maxY <= height }).sorted(by: { above, below in above.frame.maxY > below.frame.maxY }) {
            guard view.frame.maxY >= highest - neighbourReach, view.frame.maxY > visible.minY else { break }
            cuts.append((view, view.frame.height))
            highest = min(highest, view.frame.minY)
        }
        return cuts
    }

    /// Slides every moved view back; with `animated` false, at once, as before the note's text changes.
    func close(animated: Bool) {
        for split in splits.values { close(split, animated: animated) }
    }

    /// Fades the lifted embed where it was in `view`: the picture lifted out of a row, or the whole embed, which stays
    /// drawn while it is dragged.
    func fadeLifted(at frame: CGRect, in view: UIView) {
        fade?.cover.removeFromSuperview()
        guard let textView = view.superview else { return }
        let cover = Self.fadeCover(frame: view.convert(frame, to: textView))
        textView.insertSubview(cover, aboveSubview: view)
        fade = (cover, view, frame)
        // Moved apart already: its copies take the fade, and the cover over its place hides.
        if let split = splits[ObjectIdentifier(view)] { addFade(to: split) }
    }

    private static func fadeCover(frame: CGRect) -> UIView {
        let cover = UIView(frame: frame)
        cover.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.7)
        cover.layer.cornerRadius = 6
        cover.isUserInteractionEnabled = false
        return cover
    }

    /// Lays the fade over both copies of the lifted view, where its picture is in each.
    private func addFade(to split: Split) {
        guard let fade, fade.view === split.view else { return }
        for container in [split.before, split.after] {
            container.subviews.first?.addSubview(Self.fadeCover(frame: fade.frame))
        }
        fade.cover.isHidden = true
    }

    /// Ends the drag's changes: every view back and shown, the lifted picture no longer faded.
    func reset() {
        close(animated: false)
        fade?.cover.removeFromSuperview()
        fade = nil
    }

    /// The picture of a view moved apart that its two parts show; nil for a view in its place.
    func copiedImage(of view: UIView) -> UIImage? {
        (splits[ObjectIdentifier(view)]?.before.subviews.first as? UIImageView)?.image
    }

    /// The part `frame` of what `view` draws, drawn from its layers: drawn from the screen, a view the drag has lifted
    /// or one hidden here is empty. The view is shown for the drawing only.
    static func layerImage(of view: UIView, in frame: CGRect, scale: CGFloat) -> UIImage {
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

    /// Where the two parts of a view moved apart are shown, in the text view; nil for a view in its place.
    func shownParts(of view: UIView) -> (before: CGRect, after: CGRect)? {
        splits[ObjectIdentifier(view)].map { split in (split.before.frame, split.after.frame) }
    }

    // MARK: Splitting a view

    private func makeSplit(of view: UIView, in textView: UITextView) -> Split? {
        // Copies drawn from the view's layers. A snapshot of the screen came out empty on an iPhone, taken once the view
        // was hidden here (or by the system, for the lifted view), and the note went black behind the drop line.
        let image = Self.layerImage(of: view, in: view.bounds, scale: textView.traitCollection.displayScale)
        let beforeCopy = UIImageView(image: image)
        let afterCopy = UIImageView(image: image)
        let before = UIView(frame: view.frame)
        let after = UIView(frame: view.frame)
        for (container, copy) in [(before, beforeCopy), (after, afterCopy)] {
            container.clipsToBounds = true
            container.isUserInteractionEnabled = false
            copy.frame = CGRect(origin: .zero, size: view.bounds.size)
            container.addSubview(copy)
            textView.insertSubview(container, aboveSubview: view)
        }
        let split = Split(view: view, before: before, after: after)
        // Laid out at rest first, so opening slides from where the view is.
        place(split, of: view, cutAt: 0, isLine: true, apart: 0)
        view.alpha = 0
        splits[ObjectIdentifier(view)] = split
        addFade(to: split)
        return split
    }

    /// Clips the two copies to each side of `edge`, a height (a line) or a width (a bar) in the view, and moves them
    /// `apart` points away from it.
    private func place(_ split: Split, of view: UIView, cutAt edge: CGFloat, isLine: Bool, apart: CGFloat) {
        let frame = view.frame
        let length = isLine ? frame.height : frame.width
        let cut = min(max(edge, 0), length)
        split.cut = cut
        split.isLine = isLine
        let beforePart: CGRect
        let afterPart: CGRect
        if isLine {
            beforePart = CGRect(x: frame.minX, y: frame.minY - apart, width: frame.width, height: cut)
            afterPart = CGRect(x: frame.minX, y: frame.minY + cut + apart, width: frame.width, height: length - cut)
        } else {
            beforePart = CGRect(x: frame.minX - apart, y: frame.minY, width: cut, height: frame.height)
            afterPart = CGRect(x: frame.minX + cut + apart, y: frame.minY, width: length - cut, height: frame.height)
        }
        for (container, part, shift) in [(split.before, beforePart, -apart), (split.after, afterPart, apart)] {
            container.frame = part
            // The copy stays over the view, moved by the shift only.
            let copyOrigin = isLine ? CGPoint(x: 0, y: frame.minY + shift - part.minY) : CGPoint(x: frame.minX + shift - part.minX, y: 0)
            container.subviews.first?.frame = CGRect(origin: copyOrigin, size: frame.size)
        }
    }

    private func close(_ split: Split, animated: Bool) {
        split.generation += 1
        let generation = split.generation
        let finish = { [weak self] in
            guard split.generation == generation else { return }
            split.before.removeFromSuperview()
            split.after.removeFromSuperview()
            split.view?.alpha = 1
            if let self, let fade = self.fade, fade.view === split.view { fade.cover.isHidden = false }
            if let self, let identifier = self.splits.first(where: { $0.value === split })?.key { self.splits[identifier] = nil }
        }
        guard animated, let view = split.view, !UIAccessibility.isReduceMotionEnabled else { return finish() }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.place(split, of: view, cutAt: split.cut, isLine: split.isLine, apart: 0)
        } completion: { _ in finish() }
    }

    private func animate(_ changes: @escaping () -> Void) {
        guard !UIAccessibility.isReduceMotionEnabled else { return changes() }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
    }
}
#endif
