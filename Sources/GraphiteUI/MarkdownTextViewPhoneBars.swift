/**
 * File: MarkdownTextViewPhoneBars.swift
 * -------------------------------------
 * Layer: UI
 * Description: The note's text view under the phone's glass bars: the heights they cover become its content inset, its
 *              text fades out under the bottom bar, and its scroll indicator follows the bottom bar as a scroll hides
 *              and brings it back.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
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
    /// The text view's bottom edge effect on a device, set when the editor makes it, before it is in a window: soft on the
    /// iPhone, where the text fades out under the bottom bar as under Notes' and Mail's bars. The bar is SwiftUI's, so
    /// UIKit sees no element over the text view's edge, and the automatic style drew nothing, the words showing through
    /// the glass (persona review, 2026-12-04). Rendered blocks stay under the effect (`addRenderedBlockView`).
    static func bottomEdgeStyle(on device: SettingsDevice) -> UIScrollEdgeEffect.Style {
        device == .phone ? .soft : .automatic
    }

    /// The phone's bars are counted once, as the content inset below (`applyPhoneBarsInsets`). Left to itself UIKit added
    /// iPhone Duo's status bar and home indicator a second time: 48 points above a note for a bar of 24, and a short note
    /// moved as the keyboard rose (2026-12-24).
    static func insetAdjustment(on device: SettingsDevice) -> UIScrollView.ContentInsetAdjustmentBehavior {
        device == .phone ? .never : .automatic
    }

    var isPhoneBottomBarHiddenByScroll: Bool {
        get { phoneBars.isBottomBarHiddenByScroll }
        set { phoneBars.isBottomBarHiddenByScroll = newValue }
    }

    /// Takes the covered top as the content inset: the first line starts below the navigation bar while the text runs
    /// under it. A view resting at its top stays there; one scrolled into the note keeps its offset, so nothing moves.
    func applyPhoneBarsInsets(previousTop: CGFloat) {
        let offset = contentOffset.y
        let topInsetChanges = contentInset.top != phoneBars.covered.top
        if topInsetChanges {
            contentInset.top = phoneBars.covered.top
        }
        let restingOffset = PhoneDocumentUnderBars.offsetAfterTopInsetChange(offset: offset, previousTop: previousTop, newTop: phoneBars.covered.top)
        if restingOffset != contentOffset.y { contentOffset.y = restingOffset }
        updatePhoneBarsBottomInset()
        if topInsetChanges { didChangeBarsInsets?() }
    }

    /// The covered bottom, the bottom bar's or the keyboard's, becomes the content inset while the view reaches the
    /// window's bottom edge under it; a view that ends above them leaves it out already. Called as the view's frame changes.
    func updatePhoneBarsBottomInset() {
        let reachesBottom = window.map { window in convert(bounds, to: window).maxY >= window.bounds.maxY - 0.5 } ?? false
        let bottom = PhoneDocumentUnderBars.contentBottomInset(covered: phoneBars.covered.bottom, reachesWindowBottom: reachesBottom)
        let previousBottom = contentInset.bottom
        if previousBottom != bottom {
            contentInset.bottom = bottom
            didChangeBarsInsets?()
            keyboardRoomDidChange(from: previousBottom)
        }
        let indicatorBottom = PhoneDocumentUnderBars.indicatorBottomInset(covered: bottom, homeIndicator: window?.safeAreaInsets.bottom ?? 0,
                                                                          isBottomBarHiddenByScroll: phoneBars.isBottomBarHiddenByScroll)
        let indicatorInsets = UIEdgeInsets(top: phoneBars.covered.top, left: 0, bottom: indicatorBottom, right: 0)
        if verticalScrollIndicatorInsets != indicatorInsets { verticalScrollIndicatorInsets = indicatorInsets }
    }
}
#endif
