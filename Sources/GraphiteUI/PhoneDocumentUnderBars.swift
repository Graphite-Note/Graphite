/**
 * File: PhoneDocumentUnderBars.swift
 * ----------------------------------
 * Layer: UI
 * Description: On the iPhone a document hosted from UIKit (the note's text view) runs under the glass bars, as the
 *              reading view's scroll view does, so the space a hidden bottom bar leaves shows the document.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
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
    /// The edges to reach: on every phone the top (status and navigation bars) and the bottom (the bottom bar and the
    /// home indicator), in every width: iPhone Duo's open display ended the text above the home indicator, a blank band
    /// its closed one does not have. Only an edge the document itself lies against counts, so a row of tabs above the
    /// note stays above it. The keyboard's safe area is kept, so text being typed stays above the keyboard. The iPad and
    /// the Mac keep their layout.
    static func edges(isPhone: Bool) -> Edge.Set {
        isPhone ? [.top, .bottom] : []
    }

    /// The text view's bottom content inset: the covered height while the view reaches the window's bottom edge, under
    /// the bottom bar and the home indicator; none once the keyboard ends the view above itself.
    static func contentBottomInset(covered: CGFloat, reachesWindowBottom: Bool) -> CGFloat {
        reachesWindowBottom ? covered : 0
    }

    /// The scroll indicator's bottom inset: the bottom bar's whole height while it shows, only the home indicator's
    /// once a scroll hid it, so the indicator follows the bar.
    static func indicatorBottomInset(covered: CGFloat, homeIndicator: CGFloat, isBottomBarHiddenByScroll: Bool) -> CGFloat {
        isBottomBarHiddenByScroll ? min(homeIndicator, covered) : covered
    }

    /// The content offset after the covered top changed from `previousTop` to `newTop`: a view resting at its top
    /// stays at its top (its first line below the navigation bar); a view scrolled into the note keeps its offset, so
    /// the text does not move.
    static func offsetAfterTopInsetChange(offset: CGFloat, previousTop: CGFloat, newTop: CGFloat) -> CGFloat {
        offset <= -previousTop + 0.5 ? -newTop : offset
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
private struct RunningUnderPhoneBars: ViewModifier {
    let edges: Edge.Set
    @State private var coveredInsets = EdgeInsets()

    /// One chain whatever the edges, so nothing here can make the editor again.
    func body(content: Content) -> some View {
        content
            .environment(\.phoneBarsCoveredInsets, edges.isEmpty ? EdgeInsets() : coveredInsets)
            .ignoresSafeArea(.container, edges: edges)
            .onGeometryChange(for: EdgeInsets.self) { geometry in geometry.safeAreaInsets } action: { insets in coveredInsets = insets }
    }
}

extension View {
    /// Lets a document hosted from UIKit run under the phone's bars (`PhoneDocumentUnderBars`).
    func runningUnderPhoneBars() -> some View {
        modifier(RunningUnderPhoneBars(edges: PhoneDocumentUnderBars.edges(isPhone: PencilToolbarStyle.isPhone)))
    }
}
#endif
