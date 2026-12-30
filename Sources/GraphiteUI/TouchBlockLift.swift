/**
 * File: TouchBlockLift.swift
 * --------------------------
 * Layer: UI
 * Description: What shows that a finger holds a block of Live Preview on the iPad and the iPhone: the block's lines
 *              tint and the handle springs up beside them as it is picked up, and the tint settles on the block where
 *              it is put down.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit

@MainActor
final class TouchBlockLift {
    private var tint: UIView?
    private static let tintOpacity: CGFloat = 0.12
    /// How far past the text column the tint reaches on each side.
    private static let tintOutset: CGFloat = 4
    /// How long the tint takes to leave a block put down.
    private static let fadeSeconds: TimeInterval = 0.35

    /// The block was picked up: its lines, `range`, tint, and its handle springs to size.
    func pickUp(_ range: NSRange, handle: UIView, in textView: UITextView) {
        removeTint(animated: false)
        guard let frame = Self.frame(of: range, in: textView) else { return }
        let tint = addTint(frame: frame, to: textView)
        textView.bringSubviewToFront(handle)
        guard !GraphiteMotion.isReduced else { return }
        handle.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        tint.alpha = 0
        tint.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        GraphiteMotion.animate(GraphiteMotion.animation(for: .control)) {
            handle.transform = .identity
            tint.transform = .identity
            tint.alpha = 1
        }
    }

    /// The block was put down at `range`: the tint settles onto it there and fades.
    func settle(on range: NSRange, in textView: UITextView) {
        removeTint(animated: false)
        textView.layoutIfNeeded()
        guard let frame = Self.frame(of: range, in: textView) else { return }
        let tint = addTint(frame: frame, to: textView)
        if !GraphiteMotion.isReduced {
            tint.transform = CGAffineTransform(scaleX: 1.03, y: 1.03)
            GraphiteMotion.animate(GraphiteMotion.animation(for: .control)) { tint.transform = .identity }
        }
        removeTint(animated: true)
    }

    /// Takes the tint away, as when the block is let go where it was.
    func removeTint(animated: Bool) {
        guard let tint else { return }
        self.tint = nil
        guard animated else { return tint.removeFromSuperview() }
        UIView.animate(withDuration: Self.fadeSeconds, delay: 0, options: [.curveEaseIn, .allowUserInteraction],
                       animations: { tint.alpha = 0 }, completion: { _ in tint.removeFromSuperview() })
    }

    private func addTint(frame: CGRect, to textView: UITextView) -> UIView {
        let tint = UIView(frame: frame)
        tint.backgroundColor = textView.tintColor.withAlphaComponent(Self.tintOpacity)
        tint.layer.cornerRadius = 6
        tint.layer.cornerCurve = .continuous
        tint.isUserInteractionEnabled = false
        textView.addSubview(tint)
        self.tint = tint
        return tint
    }

    /// The text column's width over the paragraphs that hold `range`, in the text view's coordinates.
    private static func frame(of range: NSRange, in textView: UITextView) -> CGRect? {
        let length = textView.textStorage.length
        guard length > 0, range.location < length, let textLayoutManager = textView.textLayoutManager,
              let contentManager = textLayoutManager.textContentManager else { return nil }
        let start = contentManager.documentRange.location
        let lastCharacter = min(max(range.location, NSMaxRange(range) - 1), length - 1)
        guard let first = contentManager.location(start, offsetBy: range.location),
              let last = contentManager.location(start, offsetBy: lastCharacter) else { return nil }
        textLayoutManager.ensureLayout(for: NSTextRange(location: first))
        textLayoutManager.ensureLayout(for: NSTextRange(location: last))
        guard let firstFragment = textLayoutManager.textLayoutFragment(for: first),
              let lastFragment = textLayoutManager.textLayoutFragment(for: last) else { return nil }
        let top = firstFragment.layoutFragmentFrame.minY
        let bottom = lastFragment.layoutFragmentFrame.maxY
        guard bottom > top else { return nil }
        let inset = textView.textContainerInset
        return CGRect(x: inset.left - tintOutset, y: inset.top + top,
                      width: textView.bounds.width - inset.left - inset.right + 2 * tintOutset, height: bottom - top)
    }
}
#endif
