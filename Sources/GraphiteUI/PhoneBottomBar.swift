/**
 * File: PhoneBottomBar.swift
 * --------------------------
 * Layer: UI
 * Description: The iPhone's bottom bar under a document: Links, a Find pill (with the tab count once two tabs are open)
 *              and New Note as its one primary button, in Liquid Glass; it hides on scroll down and with the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Set by a document that needs the bottom of a phone's screen for itself, as a PDF's pen palette docked there does:
/// the phone's bottom bar leaves while it is true.
struct PhoneBottomEdgeNeededPreferenceKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

#if canImport(UIKit)
/// What the phone's bottom bar asks of its window. The actions always act on the same window, so two values are equal when
/// they show the same buttons, and the bar does not update needlessly.
struct PhoneBottomBarActions: Equatable {
    /// Nil while no note is in front: the Links button then leaves the bar.
    let showLinks: (() -> Void)?
    let find: () -> Void
    let showTabs: () -> Void
    let newNote: () -> Void

    static func == (leftActions: PhoneBottomBarActions, rightActions: PhoneBottomBarActions) -> Bool {
        (leftActions.showLinks == nil) == (rightActions.showLinks == nil)
    }
}

/// The iPhone's bar below a document, laid out as Apple's own iOS 26 apps lay out theirs (Mail, Notes): a Find field
/// in the middle and the one primary action, New Note, tinted on its own at the trailing end. Links (backlinks and the
/// outline) leads while a note is open; the open tabs show as a count in the Find pill only when there are two or
/// more. History is the navigation bar's Back and its long press (`PhoneBackButton`), the file list its Home
/// (`PhoneHomeButton`), and the command palette behind `>` in Find. While a document scrolls down the bar slides away, and it comes back on a scroll
/// up (`PhoneBottomBarScrollVisibility`); it leaves with the keyboard and comes back when the keyboard goes.
struct PhoneBottomBar: View {
    let tabCount: Int
    /// False while the keyboard is up or the document needs the bottom of the screen.
    let isShown: Bool
    /// True while a palette is over the window: the bar rose with the keyboard under it, its Find field beside the panel's.
    var isCoveredByPalette = false
    /// The document in front; another one brings the bar back.
    let documentIdentity: String?
    let accent: Color
    let actions: PhoneBottomBarActions
    /// Set only when the scroll's verdict flips, not at every offset, so scrolling updates no view.
    @State private var isHiddenByScroll = false

    static let controlHeight: CGFloat = 48

    var body: some View {
        ZStack {
            if isShown {
                bar
                    .offset(y: isHiddenByScroll ? Self.controlHeight + 40 : 0)
                    .opacity(isHiddenByScroll ? 0 : 1)
                    .allowsHitTesting(!isHiddenByScroll)
                    .transition(.opacity.combined(with: .offset(y: Self.controlHeight)))
            }
        }
        .animation(GraphiteMotion.animation(for: .surface), value: isShown)
        .animation(GraphiteMotion.animation(for: .surface), value: isHiddenByScroll)
        // Gone at once as the panel's own field comes; back with a fade when the panel goes.
        .opacity(isCoveredByPalette ? 0 : 1)
        .animation(isCoveredByPalette ? nil : GraphiteMotion.animation(for: .control), value: isCoveredByPalette)
        .background {
            PhoneBottomBarScrollWatcher(isActive: isShown, documentIdentity: documentIdentity) { isHidden in isHiddenByScroll = isHidden }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private var bar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if let showLinks = actions.showLinks {
                    Button(action: showLinks) {
                        Image(systemName: "link")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: Self.controlHeight, height: Self.controlHeight)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Links and Outline")
                    .explained(.linksAndOutline)
                    .accessibilityIdentifier("phoneBottomBarLinks")
                    // The bar keeps its size at the accessibility text sizes; a long press shows the button large, as the system's bars do.
                    .accessibilityShowsLargeContentViewer { Label("Links and Outline", systemImage: "link") }
                }
                findPill
                Button(action: actions.newNote) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: Self.controlHeight, height: Self.controlHeight)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(accent).interactive(), in: Circle())
                .accessibilityLabel("New Note")
                .explained(.newNote)
                .gettingStartedTip(.newNote, arrowEdge: .bottom)
                .accessibilityIdentifier("phoneBottomBarNewNote")
                .accessibilityShowsLargeContentViewer { Label("New Note", systemImage: "square.and.pencil") }
            }
        }
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
        // The control's own size, not the text size: the bar keeps one height, as the system's bars do.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var findPill: some View {
        HStack(spacing: 0) {
            Button(action: actions.find) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.primary)
                    // The label colour, not a placeholder grey: on the glass over a note's text or a picture the grey came to
                    // about 2:1 (iPhone review, 2026-12-03). It says what it finds: a note by its name, or a command after ">".
                    Text("Find Note")
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16)
                .frame(maxWidth: .infinity, minHeight: Self.controlHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Find Note")
            .explained(.findNote)
            .gettingStartedTip(.findNote, arrowEdge: .bottom)
            .accessibilityIdentifier("phoneBottomBarFind")
            .accessibilityShowsLargeContentViewer { Label("Find Note", systemImage: "magnifyingglass") }
            if tabCount > 1 {
                Button(action: actions.showTabs) {
                    TabCountLabel(count: tabCount)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 19, weight: .regular))
                        .frame(width: Self.controlHeight, height: Self.controlHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show All Tabs")
                .accessibilityValue("\(tabCount) open")
                .explained(.allTabs)
                .accessibilityIdentifier("phoneBottomBarTabs")
                .accessibilityShowsLargeContentViewer { Label("\(tabCount) Tabs", systemImage: "square.on.square") }
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .padding(.trailing, tabCount > 1 ? 0 : 16)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular.interactive(), in: Capsule())
        .animation(GraphiteMotion.animation(for: .control), value: tabCount > 1)
    }
}

/// Follows the scroll view a finger last moved in the window (a note, the reading view, a PDF) and reports each new
/// offset to the bar's `PhoneBottomBarScrollVisibility`, momentum included. A pan recognizer on the window, recognized
/// with every other gesture and cancelling no touch, finds the scroll view under the finger; its offset is then
/// observed until a finger moves in another.
private struct PhoneBottomBarScrollWatcher: UIViewRepresentable {
    let isActive: Bool
    let documentIdentity: String?
    let hiddenChanged: (Bool) -> Void

    func makeUIView(context: Context) -> WatcherView { WatcherView() }

    func updateUIView(_ view: WatcherView, context: Context) {
        view.hiddenChanged = hiddenChanged
        view.setActive(isActive)
        view.show(documentIdentity: documentIdentity)
    }

    static func dismantleUIView(_ view: WatcherView, coordinator: ()) { view.stopWatching() }

    final class WatcherView: UIView, UIGestureRecognizerDelegate {
        private(set) var isActive = true
        var hiddenChanged: ((Bool) -> Void)?
        private var visibility = PhoneBottomBarScrollVisibility()
        private var documentIdentity: String?
        private var recognizer: UIPanGestureRecognizer?
        private weak var watchedScrollView: UIScrollView?
        /// Reads the watched scroll view's offset once a frame while it moves, momentum included, and stops when it rests.
        private var displayLink: CADisplayLink?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            guard let window else { return stopWatching() }
            let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(fingerMoved(_:)))
            panRecognizer.cancelsTouchesInView = false
            panRecognizer.delaysTouchesBegan = false
            panRecognizer.delaysTouchesEnded = false
            panRecognizer.delegate = self
            window.addGestureRecognizer(panRecognizer)
            recognizer = panRecognizer
        }

        /// The bar coming back after the keyboard shows it, even if a scroll had hidden it before the keyboard came up:
        /// offsets are not read while the keyboard is up, so nothing else would bring it back.
        func setActive(_ newValue: Bool) {
            guard newValue != isActive else { return }
            isActive = newValue
            if newValue, visibility.barReturned() {
                reportHidden(false)
                follower(of: watchedScrollView)?.isPhoneBottomBarHiddenByScroll = false
            }
        }

        /// Another document in front brings the bar back.
        func show(documentIdentity newIdentity: String?) {
            guard newIdentity != documentIdentity else { return }
            documentIdentity = newIdentity
            let wasHidden = visibility.isHidden
            visibility.reset()
            follower(of: watchedScrollView)?.isPhoneBottomBarHiddenByScroll = false
            watchedScrollView = nil
            stopReadingOffsets()
            if wasHidden { reportHidden(false) }
        }

        /// Tells the bar, after the view update that asked: SwiftUI state is not changed while it updates its views.
        private func reportHidden(_ isHidden: Bool) {
            DispatchQueue.main.async { [weak self] in self?.hiddenChanged?(isHidden) }
        }

        func stopWatching() {
            stopReadingOffsets()
            watchedScrollView = nil
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
        }

        @objc private func fingerMoved(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .began, isActive, let window else { return }
            guard let scrollView = Self.verticalScrollView(under: recognizer.location(in: window), in: window) else { return }
            if scrollView !== watchedScrollView {
                follower(of: watchedScrollView)?.isPhoneBottomBarHiddenByScroll = false
                follower(of: scrollView)?.isPhoneBottomBarHiddenByScroll = visibility.isHidden
                watchedScrollView = scrollView
                visibility.beginWatchingAnotherScrollView()
            }
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(readOffset))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        private func stopReadingOffsets() {
            displayLink?.invalidate()
            displayLink = nil
        }

        @objc private func readOffset() {
            guard let scrollView = watchedScrollView, scrollView.window != nil else { return stopReadingOffsets() }
            if !scrollView.isTracking && !scrollView.isDragging && !scrollView.isDecelerating { stopReadingOffsets() }
            guard isActive else { return }
            let topInset = scrollView.adjustedContentInset.top
            let offset = scrollView.contentOffset.y + topInset
            let maximumOffset = scrollView.contentSize.height + topInset + scrollView.adjustedContentInset.bottom - scrollView.bounds.height
            let wasHidden = visibility.isHidden
            visibility.scrolled(to: offset, maximumOffset: maximumOffset, at: CACurrentMediaTime())
            guard visibility.isHidden != wasHidden else { return }
            hiddenChanged?(visibility.isHidden)
            follower(of: scrollView)?.isPhoneBottomBarHiddenByScroll = visibility.isHidden
        }

        /// The note's text view, whose scroll indicator follows the bar (`PhoneBottomBarFollowing`).
        private func follower(of scrollView: UIScrollView?) -> PhoneBottomBarFollowing? {
            scrollView as? PhoneBottomBarFollowing
        }

        /// The innermost scroll view under the point whose content is taller than it, the document's own.
        static func verticalScrollView(under point: CGPoint, in window: UIWindow) -> UIScrollView? {
            var view = window.hitTest(point, with: nil)
            while let candidate = view {
                if let scrollView = candidate as? UIScrollView, scrollView.isScrollEnabled,
                   scrollView.contentSize.height > scrollView.bounds.height + 1 { return scrollView }
                view = candidate.superview
            }
            return nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}
#endif
