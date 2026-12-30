/**
 * File: MarkdownTextViewKeyboardRoom.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Keeps the place being written in sight as the keyboard covers the bottom of the note: the cursor, or on
 *              the phone a field inside a rendered block such as a property's value.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import Foundation

/// How far a scroll view has to move for a place in it to be seen above the keyboard.
enum KeyboardRoom {
    /// The room kept between the place and the edges of the part in sight.
    static let margin: CGFloat = 12

    /// The offset that shows `place` (in the content's coordinates) between the covered top and bottom, moving no further
    /// than needed; nil when it is in sight already, so a note that fits does not move as the keyboard comes.
    static func offset(showing place: CGRect, currentOffset: CGFloat, viewHeight: CGFloat, coveredTop: CGFloat, coveredBottom: CGFloat) -> CGFloat? {
        let top = currentOffset + coveredTop, bottom = currentOffset + viewHeight - coveredBottom
        guard bottom > top else { return nil }
        // Never so far that the place's own start leaves the part in sight.
        if place.maxY > bottom { return currentOffset + min(place.maxY + margin - bottom, max(place.minY - margin - top, 0)) }
        if place.minY < top { return max(currentOffset + place.minY - margin - top, -coveredTop) }
        return nil
    }

    /// `place` without the empty room kept below the text, which begins at `textBottom`; a place all in that room as it is.
    static func withoutRoomBelowText(_ place: CGRect, textBottom: CGFloat) -> CGRect {
        guard place.minY < textBottom, place.maxY > textBottom else { return place }
        return CGRect(x: place.minX, y: place.minY, width: place.width, height: textBottom - place.minY)
    }
}

/// A scroll made for the room a keyboard takes, which is taken back if that room turns out another one just after.
struct KeyboardRoomScroll {
    let start: CGFloat
    let end: CGFloat
    let startTime: TimeInterval
    /// SwiftUI's first word on a keyboard came 8 milliseconds before the right one (iPhone Duo, iOS 27.2, 2026-12-29). A
    /// person who starts to scroll meanwhile takes longer, and the scroll itself is not over.
    static let secondsToTakeBack: TimeInterval = 0.2

    /// Whether the view at `offset` is still on this scroll's way, so nothing else has moved it.
    func canBeTakenBack(at time: TimeInterval, offset: CGFloat) -> Bool {
        time - startTime <= Self.secondsToTakeBack && offset >= min(start, end) - 1 && offset <= max(start, end) + 1
    }
}

#if canImport(UIKit)
import UIKit

extension MarkdownTextView {
    /// Once the keyboard is up the system scrolls the cursor's line into sight, and with it, when that line is the last, all
    /// the room kept below the text (`EditorRoomBelowText`): a note of two lines went up under the iPhone's navigation bar,
    /// and on the iPad a tap on the last line of a note that fits scrolled its heading away (HUNT-1911).
    ///
    /// UIKit's layout passes scroll to the cursor as well, once a block above or below it has taken another height: with the
    /// keyboard up, a note scrolled down went back to its cursor thousands of points above (HUNT-2131). What brings the
    /// cursor back on purpose, a letter typed or the cursor moved, ends `isScrolledFromCursor` first.
    override func scrollRectToVisible(_ textPlace: CGRect, animated: Bool) {
        let place = placeOfCursorBesidePictures(insteadOf: textPlace)
        if isScrolledFromCursor, isFirstResponder, isAtCursor(place) { return }
        let shownPlace = KeyboardRoom.withoutRoomBelowText(place, textBottom: contentSize.height - textContainerInset.bottom)
        let start = contentOffset.y
        super.scrollRectToVisible(shownPlace, animated: animated)
        // UIKit scrolls to the cursor for a keyboard too, some milliseconds before the room it takes is right (HUNT-2152).
        if isFirstResponder, contentOffset.y != start {
            keyboardRoomScroll = KeyboardRoomScroll(start: start, end: contentOffset.y, startTime: Self.currentUptime)
        }
    }

    /// Whether `place` holds the cursor, and is not a match of a search or a heading elsewhere.
    private func isAtCursor(_ place: CGRect) -> Bool {
        guard let end = selectedTextRange?.end else { return false }
        return caretRect(for: end).intersects(place.insetBy(dx: -1, dy: -1))
    }

    /// Hears a field of a rendered block (a property's value, a table's cell) take the keyboard. The text view scrolls to
    /// its own cursor only, so a property added at the end of the list was typed behind the keyboard.
    func watchFieldsInBlocks() {
        let center = NotificationCenter.default
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            center.addObserver(self, selector: #selector(textInputDidBeginEditing(_:)), name: name, object: nil)
        }
    }

    @objc private func textInputDidBeginEditing(_ notification: Notification) {
        guard phoneBars.covered != .zero, let input = notification.object as? UIView, input !== self, input.isDescendant(of: self) else { return }
        isScrolledFromCursor = false
        showEditedPlace()
    }

    /// The keyboard covers more or less of the note than before: the place being written stays in sight, and a note
    /// scrolled past its end by a keyboard that has gone comes back to it.
    func keyboardRoomDidChange(from previousBottom: CGFloat) {
        setNeedsLayout()
        guard window != nil else { return }
        let isTakenBack = takeBackKeyboardRoomScroll()
        if contentInset.bottom > previousBottom || isTakenBack, !isScrolledFromCursor { showEditedPlace() }
        if contentInset.bottom > previousBottom { return }
        guard !isTracking, !isDecelerating else { return }
        layoutIfNeeded()
        let highest = max(-adjustedContentInset.top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        if contentOffset.y > highest { scroll(to: highest) }
    }

    /// Scrolls the cursor, or the field of a rendered block being typed in, clear of the bars and the keyboard.
    private func showEditedPlace() {
        guard let place = editedPlace,
              let offset = KeyboardRoom.offset(showing: place, currentOffset: contentOffset.y, viewHeight: bounds.height,
                                               coveredTop: adjustedContentInset.top, coveredBottom: adjustedContentInset.bottom) else { return }
        keyboardRoomScroll = KeyboardRoomScroll(start: contentOffset.y, end: offset, startTime: Self.currentUptime)
        scroll(to: offset)
    }

    /// Goes back to where the last scroll for the keyboard began, when the room it was made for has just changed: the
    /// place being written may have been in sight all along.
    private func takeBackKeyboardRoomScroll() -> Bool {
        defer { keyboardRoomScroll = nil }
        guard let scroll = keyboardRoomScroll, !isTracking, scroll.canBeTakenBack(at: Self.currentUptime, offset: contentOffset.y) else { return false }
        setContentOffset(CGPoint(x: contentOffset.x, y: scroll.start), animated: false)
        return true
    }

    /// Frame by frame rather than in an animation block: the text is laid out for the part in sight, and an animation to
    /// the last offset would leave blank what is still seen on the way there.
    private func scroll(to offset: CGFloat) {
        setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: !GraphiteMotion.isReduced)
    }

    /// Where the person writes, in the text view's coordinates; nil while nothing in it has the keyboard.
    private var editedPlace: CGRect? {
        guard let input = isFirstResponder ? self : Self.firstResponder(in: self) else { return nil }
        guard let textInput = input as? any UITextInput, let end = textInput.selectedTextRange?.end else { return convert(input.bounds, from: input) }
        let caret = textInput.caretRect(for: end)
        guard !caret.isNull, !caret.isInfinite else { return nil }
        return convert(caret, from: input)
    }

    private static func firstResponder(in view: UIView) -> UIView? {
        for subview in view.subviews {
            if subview.isFirstResponder { return subview }
            if let responder = firstResponder(in: subview) { return responder }
        }
        return nil
    }
}
#endif
