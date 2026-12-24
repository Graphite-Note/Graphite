/**
 * File: WelcomeTour.swift
 * -----------------------
 * Layer: UI
 * Description: The welcome tour that shows once on a device, and the pictures it asks for at launch.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// Whether this device has seen the welcome tour. It shows once, the first time Graphite
/// starts; Settings › General › Welcome Tour and the welcome screen show it again.
enum WelcomeTourPreference {
    static let shownKey = "GraphiteWelcomeTourShown"
}

/// Shows the welcome tour the first time Graphite starts on this device, once the last vault
/// has reopened or failed to, so the tour opens over the vault or the welcome screen rather
/// than over a window that is still changing. Closing the tour, by any means, marks it seen.
struct FirstLaunchWelcomeTour: ViewModifier {
    /// False until the launch has settled, and always false for a launch that hosts tests.
    let isReadyToShow: Bool
    /// Whether this launch would show the tour, so its pictures are asked for from the start: while the last vault
    /// reopens, the copy installed with the app is found (or, without it, downloaded) rather than when the tour opens
    /// and the first page waits (HUNT-270). False for a launch that hosts tests, which fetch nothing.
    var fetchesPicturesAtLaunch = false
    /// Set by the welcome screen's Take the Tour. The window presents that tour too, so it stays open when iPhone Duo is
    /// unfolded, which makes the welcome screen anew (seen 2026-12-24).
    @Binding var isAskedFor: Bool
    /// What the iPhone's last page needs to create a vault or open a folder.
    var vaultActions: WelcomeTourVaultActions?
    @AppStorage(WelcomeTourPreference.shownKey) private var hasBeenShown = false
    @Environment(AddOnLibrary.self) private var addOns: AddOnLibrary?

    func body(content: Content) -> some View {
        content
            .task {
                // The iPhone's tour draws its own pictures and fetches none.
                guard fetchesPicturesAtLaunch, !hasBeenShown, WelcomeTour.showsScreenshots(WelcomeTourPage.pages(for: .current)),
                      let pack = WelcomeTourScreenshotPack.forThisPlatform else { return }
                addOns?.download(pack)
            }
            .welcomeTour(isPresented: Binding(get: { isAskedFor || isReadyToShow && !hasBeenShown }, set: { isPresented in
                if !isPresented { hasBeenShown = true; isAskedFor = false }
            }), vaultActions: vaultActions)
    }
}

extension View {
    /// Presents the welcome tour: over the whole screen on iPad and iPhone, so the
    /// screenshots are large enough to read, and as a large sheet on the Mac. The iPhone shows its own pages, the last of which
    /// chooses a vault through `vaultActions`.
    func welcomeTour(isPresented: Binding<Bool>, vaultActions: WelcomeTourVaultActions? = nil) -> some View {
        #if canImport(UIKit)
        fullScreenCover(isPresented: isPresented) {
            WelcomeTour(pages: WelcomeTourPage.pages(for: .current), vaultActions: vaultActions)
        }
        #else
        sheet(isPresented: isPresented) {
            WelcomeTour(pages: WelcomeTourPage.pagesOnThisPlatform)
                .frame(minWidth: 960, idealWidth: 1100, minHeight: MacSheetHeight.fitting(680), idealHeight: 760)
        }
        #endif
    }
}

/// The welcome tour: pages that swipe sideways, with Back and Next below and page dots
/// between them. Skip closes it from any page, and the last page's Get Started does too. The iPhone's last page is where a
/// vault is chosen, so while no vault is open it has no Get Started: its own buttons are the way on, and no second welcome
/// screen follows the tour.
struct WelcomeTour: View {
    let pages: [WelcomeTourPage]
    /// Whether the tour is laid out for a phone: dots that share the footer's width, a footer that keeps its text size.
    let isPhoneLayout: Bool
    /// Needed by the iPhone's last page, whose buttons create a vault or open a folder; nil lays the page out without them.
    let vaultActions: WelcomeTourVaultActions?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(AddOnLibrary.self) private var addOns: AddOnLibrary?
    /// The page in view, which the scroll position and the buttons both move.
    @State private var visiblePage: WelcomeTourPage?
    /// The page the pages go back to once they have their new width, while they are being made wider or narrower.
    @State private var pageKeptWhileResizing: WelcomeTourPage?
    /// Set as Done or Get Started ends the tour, which is felt.
    @State private var isFinished = false
    /// The part of the pages' width that ends at the fold of a partly folded display, for a page of two columns to keep a
    /// column on each side; nil while no fold runs down the pages.
    @State private var foldFraction: Double?
    @Environment(\.standInDisplayFoldDivisions) private var standInDivisions

    /// - Parameter firstPage: The page shown first; the first of `pages` when nil.
    init(pages: [WelcomeTourPage], isPhoneLayout: Bool = PencilToolbarStyle.isPhone, firstPage: WelcomeTourPage? = nil,
         vaultActions: WelcomeTourVaultActions? = nil) {
        self.pages = pages
        self.isPhoneLayout = isPhoneLayout
        self.vaultActions = vaultActions
        _visiblePage = State(initialValue: firstPage)
    }

    private var currentIndex: Int {
        (pageKeptWhileResizing ?? visiblePage).flatMap { page in pages.firstIndex(of: page) } ?? 0
    }
    private var isOnLastPage: Bool { currentIndex == pages.count - 1 }
    /// Whether the last page is where a vault must be chosen: a phone's tour while no vault is open, which it ends in the
    /// page's own buttons rather than in Get Started (that would leave the tour for a welcome screen offering the same).
    private var lastPageChoosesVault: Bool { isPhoneLayout && vaultActions.map { actions in !actions.hasOpenVault() } == true }

    /// Whether any of the pages shows screenshots, which come from the add-on pack.
    static func showsScreenshots(_ pages: [WelcomeTourPage]) -> Bool {
        pages.contains { page in !page.content.screenshots.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            if isPhoneLayout { phoneHeader }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(pages) { page in
                        WelcomeTourPageView(content: page.content, vaultActions: vaultActions, closeTourForVault: page == pages.last ? { dismiss() } : nil,
                                            foldFraction: foldFraction)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $visiblePage)
            // `.hidden` still shows a scroller on a Mac set to always show scroll bars.
            .scrollIndicators(.never)
            // A scroll view draws its pages on under the side of the screen the system keeps for itself. On iPhone Duo that
            // is a strip beside the page, under the clock and the camera, where the next page's first letters showed
            // (2026-12-24): the pages end where the page in view does.
            .clipped()
            .onGeometryChange(for: Double?.self) { [standInDivisions] geometry in
                WelcomeTourPhonePageLayout.foldFraction(dividingAt: standInDivisions ?? DisplayFolds.activeDivisions(in: geometry),
                                                        pageWidth: geometry.size.width)
            } action: { fraction in foldFraction = fraction }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { oldWidth, newWidth in
                if oldWidth != newWidth { keepPageAcrossResize() }
            }
            footer
        }
        .overlay(alignment: .topTrailing) {
            if !isPhoneLayout && !isOnLastPage {
                skipButton.padding(20)
            }
        }
        .tint(accent)
        .onAppear {
            if visiblePage == nil { visiblePage = pages.first }
            // The screenshots are an add-on pack: read from the copy installed with the app, or fetched.
            if Self.showsScreenshots(pages), let pack = WelcomeTourScreenshotPack.forThisPlatform { addOns?.download(pack) }
        }
    }

    private var skipButton: some View {
        Button("Skip") { dismiss() }
            .keyboardShortcut(.cancelAction)
            // Kept to a size that stays clear of the page under it at the largest text sizes.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// On a phone Skip has a row of its own above the pages, so a page that scrolls at a large text size passes under the
    /// row's edge rather than under Skip and the status bar (seen at the largest text size, 2026-12-02). The last page
    /// keeps the row, empty, so the page does not move up.
    private var phoneHeader: some View {
        HStack {
            Spacer(minLength: 0)
            skipButton
                .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
                .opacity(isOnLastPage ? 0 : 1)
                .disabled(isOnLastPage)
                .accessibilityHidden(isOnLastPage)
        }
        .padding(.horizontal, WelcomeTourPhonePageLayout.sideMargin)
    }

    /// Back, a dot for each page and Next, never wider than the screen. On a phone the dots share what Back and Next
    /// leave them, up to 44 points each and down to the dot itself (seven dots get about 28 points on a 402-point iPhone,
    /// 44 points tall), and Next's words shrink before they would widen the row. An iPhone on TestFlight showed why
    /// (2026-12-02): five dots of a fixed 44 points made this row about 470 points wide, wider than any iPhone, so the
    /// whole tour was laid out wider than the screen and cut off at both sides.
    private var footer: some View {
        HStack(spacing: isPhoneLayout ? 8 : 12) {
            Button("Back", systemImage: "chevron.backward") { show(pageAt: currentIndex - 1) }
                .help("Back")
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .opacity(currentIndex == 0 ? 0 : 1)
                .disabled(currentIndex == 0)
            // The dots take the room between Back and Next, centered, so each dot's target grows to 44 points where there is room.
            WelcomeTourPageDots(count: pages.count, currentIndex: currentIndex, isPhone: isPhoneLayout) { index in show(pageAt: index) }
                .frame(maxWidth: .infinity)
            Button {
                if isOnLastPage { finish() } else { show(pageAt: currentIndex + 1) }
            } label: {
                Text(isOnLastPage ? (isPhoneLayout ? "Done" : "Get Started") : "Next")
                    .contentTransition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minWidth: isPhoneLayout ? 64 : 72)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .opacity(isOnLastPage && lastPageChoosesVault ? 0 : 1)
            .disabled(isOnLastPage && lastPageChoosesVault)
            .accessibilityHidden(isOnLastPage && lastPageChoosesVault)
            // Laid out before the dots, so Get Started keeps its words whole (at 375 points and the largest text size the
            // dots' share cut it to "Get Start…").
            .layoutPriority(1)
        }
        // Back comes in, and Next becomes Done and grows to its words, as a swipe or the button reaches the page.
        .animation(GraphiteMotion.animation(for: .control), value: currentIndex)
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: isFinished) { _, finished in finished }
        .padding(.horizontal, isPhoneLayout ? WelcomeTourPhonePageLayout.sideMargin : 20)
        .padding(.vertical, 16)
        // On a phone the row keeps the size of the largest standard text size, as Skip does: it has no room to grow.
        .dynamicTypeSize(isPhoneLayout ? ...DynamicTypeSize.xxxLarge : ...DynamicTypeSize.accessibility5)
    }

    /// Shows the page in view again at the pages' new width. When iPhone Duo is unfolded the scroll view kept its distance
    /// from the first page, not its page: the dots stood at the last page and the picture at the one before, with no Next
    /// to leave it by (seen 2026-12-24). Asking for the page it says it shows does nothing, so it is let go first.
    private func keepPageAcrossResize() {
        guard pageKeptWhileResizing == nil, let page = visiblePage else { return }
        pageKeptWhileResizing = page
        visiblePage = nil
        DispatchQueue.main.async {
            visiblePage = page
            pageKeptWhileResizing = nil
        }
    }

    private func finish() {
        isFinished = true
        dismiss()
    }

    private func show(pageAt index: Int) {
        guard pages.indices.contains(index) else { return }
        withAnimation(GraphiteMotion.animation(for: .surface)) { visiblePage = pages[index] }
    }
}

/// A dot for each page; the current one is wider and in the accent color. Each dot moves to
/// its page.
private struct WelcomeTourPageDots: View {
    let count: Int
    let currentIndex: Int
    let isPhone: Bool
    let showPage: (Int) -> Void

    var body: some View {
        // On a phone each dot takes a finger in 44 points of height and as much of the row's width as Back and Next leave
        // it, at most 44 points: a 7-point dot with 6 points around it was a 19-point target (the iPhone review of
        // 2026-12-01), and a fixed 44 points made the row wider than the screen (2026-12-02).
        HStack(spacing: isPhone ? 0 : 6) {
            ForEach(0..<count, id: \.self) { index in
                Button { showPage(index) } label: {
                    // The other pages' dots are buttons, so they need 3:1 against the page: the quaternary grey was 1.4:1,
                    // the secondary 3.4:1 (measured 2026-12-04).
                    let dot = Capsule()
                        .fill(index == currentIndex ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: index == currentIndex ? 20 : 7, height: 7)
                    if isPhone {
                        dot.frame(minWidth: index == currentIndex ? 22 : 9, maxWidth: 44, minHeight: 44).contentShape(Rectangle())
                    } else {
                        dot.contentShape(Rectangle().inset(by: -6))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(index + 1) of \(count)")
                .accessibilityAddTraits(index == currentIndex ? .isSelected : [])
            }
        }
        .animation(GraphiteMotion.animation(for: .control), value: currentIndex)
    }
}
