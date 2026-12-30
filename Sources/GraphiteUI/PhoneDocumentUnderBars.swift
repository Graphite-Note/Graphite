/**
 * File: PhoneDocumentUnderBars.swift
 * ----------------------------------
 * Layer: UI
 * Description: On the iPhone a document hosted from UIKit (the note's text view) runs under the glass bars, as the
 *              reading view's scroll view does, so the space a hidden bottom bar leaves shows the document.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import SwiftUI

/// Which edges of the window a document hosted from UIKit reaches on the phone. SwiftUI's own scroll views run under
/// the bars by themselves; a `UIViewRepresentable` is placed inside the safe area, so the phone's bottom bar, which
/// slides away on a scroll down without giving its height back, left a blank band where it was, and the navigation
/// bar's glass showed no text under it. Reaching the edges, the UIKit scroll view is told the heights the bars cover
/// (`EnvironmentValues.phoneBarsCoveredInsets`) and takes them as its content inset: its first line starts below the
/// navigation bar, its last line still scrolls clear of the bottom bar, the text shows under the glass, and nothing
/// moves when a bar hides or shows.
enum PhoneDocumentUnderBars {
    /// The edges to reach: on every phone the top (status and navigation bars) and the bottom (the bottom bar, the home
    /// indicator and the keyboard), in every width: iPhone Duo's open display ended the text above the home indicator, a
    /// blank band its closed one does not have. Only an edge the document itself lies against counts, so a row of tabs above
    /// the note stays above it. The iPad and the Mac keep their layout.
    static func edges(isPhone: Bool) -> Edge.Set {
        isPhone ? [.top, .bottom] : []
    }

    /// The text view's bottom content inset: the covered height while the view reaches the window's bottom edge, under
    /// the bottom bar, the home indicator or the keyboard; none for a view that ends above them.
    static func contentBottomInset(covered: CGFloat, reachesWindowBottom: Bool) -> CGFloat {
        reachesWindowBottom ? covered : 0
    }

    /// The scroll indicator's bottom inset: the bottom bar's whole height while it shows, only the home indicator's
    /// once a scroll hid it, so the indicator follows the bar. It always ends above the keyboard, whatever the bar does.
    static func indicatorBottomInset(covered: CGFloat, homeIndicator: CGFloat, isBottomBarHiddenByScroll: Bool) -> CGFloat {
        isBottomBarHiddenByScroll && covered < leastKeyboardHeight ? min(homeIndicator, covered) : covered
    }
    /// Taller than the bottom bar with the home indicator, less tall than any keyboard on the screen.
    static let leastKeyboardHeight: CGFloat = 160

    /// The content offset after the covered top changed from `previousTop` to `newTop`: a view resting at its top
    /// stays at its top (its first line below the navigation bar); a view scrolled into the note keeps its offset, so
    /// the text does not move.
    static func offsetAfterTopInsetChange(offset: CGFloat, previousTop: CGFloat, newTop: CGFloat) -> CGFloat {
        offset <= -previousTop + 0.5 ? -newTop : offset
    }
}

/// The height covered at the bottom of a document, with a keyboard up: what the keyboard reaches over it. For a keyboard
/// that takes 360 points with the bar above it, SwiftUI said 416 (the bar twice) and 56 (the bar alone) on a closed iPhone
/// Duo (iOS 27.2, 2026-12-30).
///
/// SwiftUI's number counts for less than the keyboard's reach only once it has held the whole of this keyboard: it then
/// follows a finger that pulls the keyboard down, of which the keyboard itself says nothing before the finger lifts.
@MainActor final class PhoneKeyboardCover {
    private var lastKeyboardTop: CGFloat?
    private var hasSwiftUICountedKeyboard = false

    /// - Parameters:
    ///   - safeAreaBottom: The height SwiftUI says is covered.
    ///   - documentBottom: The document's lower edge in the window, under the bars and the keyboard.
    ///   - keyboardTop: The keyboard's upper edge there, its bar included; nil while there is none.
    func coveredBottom(safeAreaBottom: CGFloat, documentBottom: CGFloat, keyboardTop: CGFloat?) -> CGFloat {
        if keyboardTop != lastKeyboardTop {
            lastKeyboardTop = keyboardTop
            hasSwiftUICountedKeyboard = false
        }
        guard let keyboardTop, keyboardTop < documentBottom else { return safeAreaBottom }
        let keyboardReach = documentBottom - keyboardTop
        if safeAreaBottom >= keyboardReach - 0.5 { hasSwiftUICountedKeyboard = true }
        return hasSwiftUICountedKeyboard ? min(safeAreaBottom, keyboardReach) : keyboardReach
    }
}

extension EnvironmentValues {
    /// The heights the phone's bars cover over a document that runs under them (`PhoneDocumentUnderBars`); zero
    /// elsewhere.
    @Entry var phoneBarsCoveredInsets = EdgeInsets()
}

#if canImport(UIKit)
import UIKit

/// A scroll view under the phone's bottom bar that moves its scroll indicator with the bar: told by the bar's scroll
/// watcher whenever a scroll hides or brings back the bar.
@MainActor protocol PhoneBottomBarFollowing: AnyObject {
    var isPhoneBottomBarHiddenByScroll: Bool { get set }
}

/// Lets a document hosted from UIKit run under the phone's bars and tells it, through the environment, the heights the
/// bars cover. Elsewhere it changes nothing.
///
/// The heights are read in the layout that places the document, never kept: as iPhone Duo opens they pass through zero, and a
/// copy taken with `onGeometryChange` stayed at that zero. The note then began under the sidebar button and could not be
/// pulled clear of it (seen in the simulator, iOS 27.2, 2026-12-24).
private struct RunningUnderPhoneBars: ViewModifier {
    let edges: Edge.Set
    @State private var keyboardTop: CGFloat?
    @State private var keyboardCover = PhoneKeyboardCover()

    /// One chain whatever the edges, so nothing here can make the editor again.
    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content
                .environment(\.phoneBarsCoveredInsets, edges.isEmpty ? EdgeInsets() : coveredInsets(in: geometry))
                // Under the keyboard too: a view that ended above it took its smaller height at once, before the keyboard had
                // risen, and the text below was blank until it covered that part.
                .ignoresSafeArea(.all, edges: edges)
        }
        .followingKeyboardTop($keyboardTop)
    }

    private func coveredInsets(in geometry: GeometryProxy) -> EdgeInsets {
        var insets = geometry.safeAreaInsets
        insets.bottom = keyboardCover.coveredBottom(safeAreaBottom: insets.bottom, documentBottom: geometry.frame(in: .global).maxY + insets.bottom,
                                                    keyboardTop: keyboardTop)
        return insets
    }
}

extension View {
    /// Lets a document hosted from UIKit run under the phone's bars (`PhoneDocumentUnderBars`).
    func runningUnderPhoneBars() -> some View {
        modifier(RunningUnderPhoneBars(edges: PhoneDocumentUnderBars.edges(isPhone: PencilToolbarStyle.isPhone)))
    }
}
#endif
