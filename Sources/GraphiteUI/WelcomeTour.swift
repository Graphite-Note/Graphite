/**
 * File: WelcomeTour.swift
 * -----------------------
 * Layer: UI
 * Description: The welcome tour that shows once on a device, and the pictures it asks for at launch.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 17/11/2026
 */

import SwiftUI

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
            .welcomeTour(isPresented: Binding(get: { isReadyToShow && !hasBeenShown }, set: { isPresented in
                if !isPresented { hasBeenShown = true }
            }))
    }
}

extension View {
    /// Presents the welcome tour: over the whole screen on iPad and iPhone, so the
    /// screenshots are large enough to read, and as a large sheet on the Mac. The iPhone shows its own pages.
    func welcomeTour(isPresented: Binding<Bool>) -> some View {
        #if canImport(UIKit)
        fullScreenCover(isPresented: isPresented) {
            WelcomeTour(pages: WelcomeTourPage.pages(for: .current))
        }
        #else
        sheet(isPresented: isPresented) {
            WelcomeTour(pages: WelcomeTourPage.pagesOnThisPlatform)
                .frame(minWidth: 960, idealWidth: 1100, minHeight: 680, idealHeight: 760)
        }
        #endif
    }
}

/// The welcome tour: pages that swipe sideways, with Back and Next below and page dots
/// between them. Skip closes it from any page, and the last page's Get Started does too.
struct WelcomeTour: View {
    let pages: [WelcomeTourPage]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(AddOnLibrary.self) private var addOns: AddOnLibrary?
    /// The page in view, which the scroll position and the buttons both move.
    @State private var visiblePage: WelcomeTourPage?

    private var currentIndex: Int {
        visiblePage.flatMap { page in pages.firstIndex(of: page) } ?? 0
    }
    private var isOnLastPage: Bool { currentIndex == pages.count - 1 }

    /// Whether any of the pages shows screenshots, which come from the add-on pack.
    static func showsScreenshots(_ pages: [WelcomeTourPage]) -> Bool {
        pages.contains { page in !page.content.screenshots.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(pages) { page in
                        WelcomeTourPageView(content: page.content, closeTourForVault: page == pages.last ? { dismiss() } : nil)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $visiblePage)
            // `.hidden` still shows a scroller on a Mac set to always show scroll bars.
            .scrollIndicators(.never)
            footer
        }
        .overlay(alignment: .topTrailing) {
            if !isOnLastPage {
                Button("Skip") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    // Kept to a size that stays clear of the page under it at the largest text sizes.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(20)
            }
        }
        .tint(accent)
        .onAppear {
            if visiblePage == nil { visiblePage = pages.first }
            // The screenshots are an add-on pack: read from the copy installed with the app, or fetched.
            if Self.showsScreenshots(pages), let pack = WelcomeTourScreenshotPack.forThisPlatform { addOns?.download(pack) }
        }
    }

    /// Fits an iPhone's width: Back, a dot for each page and Next take about 350 points.
    private var footer: some View {
        HStack(spacing: 12) {
            Button("Back", systemImage: "chevron.backward") { show(pageAt: currentIndex - 1) }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .opacity(currentIndex == 0 ? 0 : 1)
                .disabled(currentIndex == 0)
            Spacer(minLength: 0)
            WelcomeTourPageDots(count: pages.count, currentIndex: currentIndex) { index in show(pageAt: index) }
            Spacer(minLength: 0)
            Button {
                if isOnLastPage { dismiss() } else { show(pageAt: currentIndex + 1) }
            } label: {
                Text(isOnLastPage ? "Get Started" : "Next").frame(minWidth: 72)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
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
    let showPage: (Int) -> Void

    var body: some View {
        // On a phone each dot takes a finger in 44 points of height and as much width as the row leaves it (44 points for up
        // to eight pages): a 7-point dot with 6 points around it was a 19-point target (the iPhone review of 2026-12-01).
        let isPhone = PencilToolbarStyle.isPhone
        HStack(spacing: isPhone ? 0 : 6) {
            ForEach(0..<count, id: \.self) { index in
                Button { showPage(index) } label: {
                    let dot = Capsule()
                        .fill(index == currentIndex ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: index == currentIndex ? 20 : 7, height: 7)
                    if isPhone {
                        dot.frame(width: max(index == currentIndex ? 26 : 13, count <= 8 ? 44 : 30), height: 44).contentShape(Rectangle())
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
