/**
 * File: PhoneTapTargets.swift
 * ---------------------------
 * Layer: UI
 * Description: The tap areas of a fingertip in a note, larger than what is drawn: a task's checkbox, a link and a heading's
 *              fold chevron take a tap a little outside their drawing, and a ticked checkbox sends out a ring. The
 *              phone's, and the iPad's for a finger (`TapReach`).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 04/12/2026
 */

import CoreGraphics

/// How far a fingertip's tap may land outside what is drawn and still reach it, as the keyboard grows the
/// tap area of the key it expects. A checkbox reaches into the margin before it, where nothing
/// else is, and only a little towards the task's text, which a tap must still reach.
enum PhoneTapTargets {
    /// Apple's smallest comfortable touch target.
    static let minimumSide: CGFloat = 44
    /// How far a checkbox's area reaches before it, into the line's margin, and after it.
    static let checkboxLeadingReach: CGFloat = 20
    static let checkboxTrailingReach: CGFloat = 4
    /// How far a tap beside a link may land and still follow it, on either side.
    static let linkSideReach: CGFloat = 6
    /// The side of a fold chevron's button, which draws the chevron at 11 points inside it.
    static let chevronButtonSide: CGFloat = 28
    /// How far a fold chevron's area reaches: into the margin before it, above and below, and
    /// only two points towards the heading's text. With the button's own side they add up to `minimumSide` both ways: with
    /// 12 before it the area was 42 points wide.
    static let chevronLeadingReach: CGFloat = 14
    static let chevronVerticalReach: CGFloat = 8
    static let chevronTrailingReach: CGFloat = 2

    /// The size of the area that takes a tap for a fold chevron, button and reaches together.
    static var chevronAreaSize: CGSize {
        CGSize(width: chevronButtonSide + chevronLeadingReach + chevronTrailingReach,
               height: chevronButtonSide + 2 * chevronVerticalReach)
    }

    /// The area that takes a tap for a checkbox drawn in `drawn`: at least `minimumSide` tall,
    /// reaching into the margin before it.
    static func checkboxArea(around drawn: CGRect) -> CGRect {
        let height = max(drawn.height, minimumSide)
        return CGRect(x: drawn.minX - checkboxLeadingReach, y: drawn.midY - height / 2,
                      width: drawn.width + checkboxLeadingReach + checkboxTrailingReach, height: height)
    }

    /// Where a checkbox is drawn, from where its markup is laid out: the markup's rect when it has a width, else a square of
    /// the line's height at its start, as concealed characters can take no width.
    static func drawnCheckbox(inMarkup markup: CGRect) -> CGRect {
        markup.width >= 4 ? markup : CGRect(x: markup.minX, y: markup.minY, width: markup.height, height: markup.height)
    }

    /// Whether a tap at `point` reaches the checkbox drawn over the markup laid out in `markup`.
    static func isOnCheckbox(_ point: CGPoint, drawnInMarkup markup: CGRect) -> Bool {
        checkboxArea(around: drawnCheckbox(inMarkup: markup)).contains(point)
    }

    /// Where else to look for a checkbox near a tap that hit none: the lines just above and
    /// below, for a tap between two tasks.
    static func neighbouringPoints(of point: CGPoint) -> [CGPoint] {
        [CGPoint(x: point.x, y: point.y - 12), CGPoint(x: point.x, y: point.y + 12)]
    }
}

#if canImport(UIKit)
import UIKit

/// A button whose tap area reaches past its frame by `hitOutset`, for a small control drawn
/// where a larger target would cover the text beside it. On an iPad only a finger gets the reach: a Pencil or a pointer
/// (`keepsExactFrameForPrecisionInputs`) takes the frame itself.
final class OutsetHitButton: UIButton {
    var hitOutset = UIEdgeInsets.zero
    /// Whether a Pencil or pointer touch is held to the button's frame (the iPad); the phone gives every touch the reach.
    var keepsExactFrameForPrecisionInputs = false

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        contains(point, touchedBy: event?.allTouches?.first.map { touch in TapInput(touch.type) })
    }

    /// Hit-testing may run before UIKit adds the touch to its event, so the reach above can go to a Pencil or a pointer; the touch's
    /// type is known here, and such a touch outside the frame does not begin.
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard contains(touch.location(in: self), touchedBy: TapInput(touch.type)) else { return false }
        return super.beginTracking(touch, with: event)
    }

    /// Whether `point` is in the button's frame, or in its reach when a finger, or an unknown touch, made it.
    func contains(_ point: CGPoint, touchedBy input: TapInput?) -> Bool {
        let holdsToFrame = keepsExactFrameForPrecisionInputs && input != nil && input != .finger
        let outset = holdsToFrame ? UIEdgeInsets.zero : hitOutset
        return bounds.inset(by: UIEdgeInsets(top: -outset.top, left: -outset.left, bottom: -outset.bottom, right: -outset.right)).contains(point)
    }
}

/// A ticked checkbox in Live Preview sends out a ring of the accent colour that grows and fades with a spring, so the
/// tick is seen as well as felt. The checkbox itself is drawn inside the note's text and changes at once; a copy of it
/// would show its old state for a frame or two, so only the ring moves. None under Reduce Motion.
@MainActor
enum TaskTickAnimation {
    /// How much larger than the checkbox the ring grows before it is gone.
    static let endScale: CGFloat = 1.9

    static func play(in textView: UITextView, over drawnCheckbox: CGRect) {
        guard !GraphiteMotion.isReduced, !drawnCheckbox.isEmpty, drawnCheckbox.width.isFinite else { return }
        let side = min(drawnCheckbox.width, drawnCheckbox.height)
        let ring = UIView(frame: CGRect(x: drawnCheckbox.midX - side / 2, y: drawnCheckbox.midY - side / 2, width: side, height: side))
        ring.isUserInteractionEnabled = false
        ring.layer.cornerRadius = side / 4
        ring.layer.borderWidth = 2
        ring.layer.borderColor = textView.tintColor.cgColor
        textView.addSubview(ring)
        UIView.animate(GraphiteMotion.spring(for: .surface)) {
            ring.transform = CGAffineTransform(scaleX: endScale, y: endScale)
            ring.alpha = 0
        } completion: {
            ring.removeFromSuperview()
        }
    }
}
#endif
