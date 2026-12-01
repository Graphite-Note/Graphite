/**
 * File: MarkdownTextViewPhoneBars.swift
 * -------------------------------------
 * Layer: UI
 * Description: The note's text view under the phone's glass bars: the heights they cover become its content inset, and
 *              its scroll indicator follows the bottom bar as a scroll hides and brings it back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import UIKit

/// The phone's glass bars over a note's text view (`PhoneDocumentUnderBars`).
struct PhoneBarsOverText: Equatable {
    /// The heights the bars cover at the top and the bottom; zero on the iPad.
    var covered = UIEdgeInsets.zero
    /// Whether a scroll hid the bottom bar, which the scroll indicator follows.
    var isBottomBarHiddenByScroll = false
}

extension MarkdownTextView: PhoneBottomBarFollowing {
    var isPhoneBottomBarHiddenByScroll: Bool {
        get { phoneBars.isBottomBarHiddenByScroll }
        set { phoneBars.isBottomBarHiddenByScroll = newValue }
    }

    /// Takes the covered top as the content inset: the first line starts below the navigation bar while the text runs
    /// under it. A view resting at its top stays there; one scrolled into the note keeps its offset, so nothing moves.
    func applyPhoneBarsInsets(previousTop: CGFloat) {
        let offset = contentOffset.y
        if contentInset.top != phoneBars.covered.top {
            contentInset.top = phoneBars.covered.top
        }
        let restingOffset = PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: offset, previousTop: previousTop, newTop: phoneBars.covered.top)
        if restingOffset != contentOffset.y { contentOffset.y = restingOffset }
        updatePhoneBarsBottomInset()
    }

    /// The covered bottom becomes the content inset only while the view reaches the window's bottom edge, under the
    /// bottom bar: with the keyboard up SwiftUI ends the view above the keyboard, and the covered height it reports
    /// then is the keyboard's, which the view's frame already leaves out. Called as the view's frame changes.
    func updatePhoneBarsBottomInset() {
        let reachesBottom = window.map { window in convert(bounds, to: window).maxY >= window.bounds.maxY - 0.5 } ?? false
        let bottom = PhoneDocumentUnderBars.contentBottomInset(covered: phoneBars.covered.bottom, reachesWindowBottom: reachesBottom)
        if contentInset.bottom != bottom { contentInset.bottom = bottom }
        let indicatorBottom = PhoneDocumentUnderBars.indicatorBottomInset(covered: bottom, homeIndicator: window?.safeAreaInsets.bottom ?? 0,
                                                                          isBottomBarHiddenByScroll: phoneBars.isBottomBarHiddenByScroll)
        let indicatorInsets = UIEdgeInsets(top: phoneBars.covered.top, left: 0, bottom: indicatorBottom, right: 0)
        if verticalScrollIndicatorInsets != indicatorInsets { verticalScrollIndicatorInsets = indicatorInsets }
    }
}
#endif
