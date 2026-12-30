/**
 * File: TabOverviewModel.swift
 * ----------------------------
 * Layer: UI
 * Description: The tab overview of one window: whether it covers the window, and the thumbnails of the tabs.
 *
 * Authors: felixchvl, Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// The tab overview of one window, as Safari's: whether it covers the window, the thumbnails
/// of the tabs as they were last seen, and, while it is shown, the previews of the files of
/// tabs without a thumbnail, which the library's tiles show too.
@MainActor @Observable
final class TabOverviewModel {
    private(set) var isPresented = false
    /// The previews of tabs without a thumbnail, by file, while the overview is shown.
    private(set) var filePreviews: [VaultPath: LibraryTilePreview] = [:]
    @ObservationIgnored let thumbnails = TabThumbnails()
    @ObservationIgnored private let clock: any ApplicationClock
    /// The vault the thumbnails were captured in; another vault's tabs never show them.
    @ObservationIgnored private var thumbnailsVaultIdentifier: UUID?
    /// A side's thumbnail waiting for its tab to settle, by tab group.
    @ObservationIgnored private var settledCaptureTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var filePreviewTask: Task<Void, Never>?
    /// Whether a palette was over the documents in the frame last drawn, which a thumbnail is read from: it would be in the
    /// picture. The palette whose command opens the overview has closed by then, and is still on the screen.
    @ObservationIgnored var isPaletteOnScreen = false
    /// The page's picture on its way into its card or back out of it; nil while none travels.
    private(set) var flight: TabCardFlight?
    /// Where each card's picture was last drawn, for the flight back into the page.
    @ObservationIgnored private var cardFrames: [UUID: CGRect] = [:]
    /// The window's tabs and sides now, which say where a flight back lands.
    @ObservationIgnored var currentLayout: (@MainActor () -> TabLayout?)?

    /// How long a tab is on screen before it is captured, so tabs passed through on the way
    /// to another are not.
    static let settleDelayMilliseconds = 1_500
    /// How often a side that is touched or still scrolls is looked at again before its tab is captured.
    static let touchPauseMilliseconds = 500
    /// How many times a tab that is still loading or being typed in is tried again.
    static let maximumSettleAttempts = 4

    /// Whether a side is being touched or still scrolls from a touch, by tab group; the tests answer it themselves.
    @ObservationIgnored private let isTouched: @MainActor (TabThumbnails, UUID) -> Bool

    init(clock: any ApplicationClock,
         isTouched: @escaping @MainActor (TabThumbnails, UUID) -> Bool = { thumbnails, groupID in thumbnails.isTouched(inGroup: groupID) }) {
        self.clock = clock
        self.isTouched = isTouched
    }

    isolated deinit {
        for task in settledCaptureTasks.values { task.cancel() }
        filePreviewTask?.cancel()
    }

    /// Shows every tab as a card. The sides on screen are captured first, before the overview
    /// covers them, but under a palette they keep the thumbnail they had; the files of tabs never captured are previewed as
    /// the library previews them.
    func present(layout: TabLayout, vaultIdentifier: UUID?, previewLoader: LibraryPreviewLoader?) {
        guard !isPresented else { return }
        forgetThumbnailsOfAnotherVault(vaultIdentifier)
        if !isPaletteOnScreen { thumbnails.captureShownTabs(in: layout) }
        thumbnails.keepThumbnails(of: layout.allTabs)
        loadFilePreviews(of: layout.allTabs, with: previewLoader)
        cardFrames = [:]
        // Under a palette nothing was captured, and an older picture would not be what the person sees.
        flight = isPaletteOnScreen ? nil : flightBetweenCardAndPage(in: layout, direction: .intoCard)
        withAnimation(Self.presentationAnimation) { isPresented = true }
    }

    /// A surface's on a touch screen; on the Mac a control's short fade.
    private static var presentationAnimation: Animation? {
        #if os(macOS)
        GraphiteMotion.animation(for: .control)
        #else
        GraphiteMotion.animation(for: .surface)
        #endif
    }

    func dismiss() {
        filePreviewTask?.cancel()
        filePreviews = [:]
        flight = currentLayout?().flatMap { layout in flightBetweenCardAndPage(in: layout, direction: .intoPage) }
        withAnimation(Self.presentationAnimation) { isPresented = false }
    }

    /// The flight of the tab in front, when its picture and the places it travels between are known. None under Reduce
    /// Motion, and none on the Mac, where a whole window is large and the pointer far from it.
    private func flightBetweenCardAndPage(in layout: TabLayout, direction: TabCardFlight.Direction) -> TabCardFlight? {
        #if os(macOS)
        return nil
        #else
        let tab = layout.activeTab
        guard !GraphiteMotion.isReduced, thumbnails.thumbnail(of: tab.id) != nil,
              let pageFrame = thumbnails.frame(ofGroup: layout.focusedGroupID) else { return nil }
        let cardFrame = direction == .intoPage ? cardFrames[tab.id] : nil
        guard direction == .intoCard || cardFrame != nil else { return nil }
        return TabCardFlight(tabID: tab.id, direction: direction, pageFrame: pageFrame, cardFrame: cardFrame,
                             keepsLeadingEdge: tab.path.map { path in DocumentKind(path: path) } == .markdown)
        #endif
    }

    /// A card says where its picture is drawn.
    func noteCardFrame(_ frame: CGRect, ofTab tabID: UUID) {
        cardFrames[tabID] = frame
        if flight?.tabID == tabID, flight?.direction == .intoCard { flight?.cardFrame = frame }
    }

    func setOffFlight(_ flightID: UUID) {
        if flight?.id == flightID { flight?.hasSetOff = true }
    }

    func finishFlight(_ flightID: UUID) {
        if flight?.id == flightID { flight = nil }
    }

    /// Captures a side's tab once it has been on screen for `settleDelayMilliseconds` and
    /// `isSettled` says its file is loaded and nothing is being typed, so a capture costs no
    /// tab switch and no keystroke; while the side is touched or still scrolls, it waits.
    /// Another tab shown on that side cancels the wait.
    func captureWhenSettled(groupID: UUID, tabID: UUID, file: VaultPath?, vaultIdentifier: UUID?, isSettled: @escaping @MainActor () -> Bool) {
        cancelSettledCapture(ofGroup: groupID)
        settledCaptureTasks[groupID] = Task { [weak self, clock] in
            for _ in 0..<Self.maximumSettleAttempts {
                do {
                    try await clock.sleep(for: .milliseconds(Self.settleDelayMilliseconds))
                    // Capturing holds the main thread for a frame or more, which shows under a scrolling finger or a pen.
                    while self.map({ model in model.isTouched(model.thumbnails, groupID) }) == true {
                        try await clock.sleep(for: .milliseconds(Self.touchPauseMilliseconds))
                    }
                } catch { return } // Cancelled: another tab is shown.
                guard let self else { return }
                guard !isPresented, !isPaletteOnScreen else { continue }
                if isSettled() {
                    forgetThumbnailsOfAnotherVault(vaultIdentifier)
                    thumbnails.captureActiveTab(ofGroup: groupID, tabID: tabID, showing: file)
                    settledCaptureTasks[groupID] = nil
                    return
                }
            }
        }
    }

    /// Stops waiting to capture the side's tab, as when the side closes.
    func cancelSettledCapture(ofGroup groupID: UUID) {
        settledCaptureTasks.removeValue(forKey: groupID)?.cancel()
    }

    private func forgetThumbnailsOfAnotherVault(_ vaultIdentifier: UUID?) {
        guard vaultIdentifier != thumbnailsVaultIdentifier else { return }
        thumbnails.removeAllThumbnails()
        thumbnailsVaultIdentifier = vaultIdentifier
    }

    /// Previews the files of the tabs without a thumbnail, one after another, off the main actor.
    private func loadFilePreviews(of tabs: [WorkspaceTab], with loader: LibraryPreviewLoader?) {
        filePreviewTask?.cancel()
        filePreviews = [:]
        guard let loader else { return }
        var seen = Set<VaultPath>()
        let paths = tabs.filter { tab in thumbnails.thumbnail(of: tab.id) == nil }.compactMap(\.path).filter { path in seen.insert(path).inserted }
        filePreviewTask = Task { [weak self] in
            for path in paths {
                let preview = await loader.preview(of: path, longerSidePixels: Int(TabThumbnails.longestSidePixels))
                guard !Task.isCancelled, let self else { return }
                filePreviews[path] = preview
            }
        }
    }
}
