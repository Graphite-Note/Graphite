/**
 * File: TabThumbnails.swift
 * -------------------------
 * Layer: UI
 * Description: The small pictures of tabs as they were last seen, for the tab overview's cards.
 *
 * Authors: felixchvl
 * Version: 0.5
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Thumbnails of the tabs as they were last seen, for the tab overview's cards, as Safari
/// keeps a picture of each page. A side's document area is captured for its active tab when
/// the overview opens, and once a tab has been on screen for a moment (`TabOverviewModel`);
/// never while switching tabs, which it would slow down. They are small, their longer side
/// at most `longestSidePixels`, and few: the `maximumThumbnailCount` most recently captured,
/// and none after a memory warning.
@MainActor
final class TabThumbnails {
    static let maximumThumbnailCount = 24
    nonisolated static let longestSidePixels: CGFloat = 640
    #if canImport(UIKit)
    /// The longer side of the picture the screen is read into, before it is made as small as it is kept. Read into the kept
    /// size at once, every pixel of the screen was averaged on the main thread, which stopped it for about two frames.
    nonisolated static let longestSideReadPixels: CGFloat = 960
    #endif

    /// A tab's picture, with the file the tab showed in it: a tab that shows another file
    /// since has a stale picture, which is let go (`keepThumbnails`).
    private struct Capture {
        let image: CGImage
        let file: VaultPath?
    }

    private var captures: [UUID: Capture] = [:]
    /// The tabs with a thumbnail, least recently captured first.
    private var captureOrder: [UUID] = []
    /// Each side's document areas, by tab group. SwiftUI can make a side's new area before
    /// it lets go of the old one, so a side can have two for a moment.
    private var documentAreas: [UUID: [WeakDocumentArea]] = [:]
    #if canImport(UIKit)
    /// Lets go of every thumbnail on a memory warning; ended with the store.
    private var memoryWarningTask: Task<Void, Never>?
    /// The pictures being made smaller off the main actor, by tab.
    private var shrinkingTasks: [UUID: Task<Void, Never>] = [:]
    #endif

    init() {
        #if canImport(UIKit)
        memoryWarningTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didReceiveMemoryWarningNotification) {
                self?.removeAllThumbnails()
            }
        }
        #endif
    }

    isolated deinit {
        #if canImport(UIKit)
        memoryWarningTask?.cancel()
        for task in shrinkingTasks.values { task.cancel() }
        #endif
    }

    func thumbnail(of tabID: UUID) -> CGImage? { captures[tabID]?.image }

    var thumbnailCount: Int { captures.count }

    /// Keeps the picture of `tabID`, which showed `file` (nil for a tab without a file).
    func store(_ thumbnail: CGImage, for tabID: UUID, showing file: VaultPath?) {
        captures[tabID] = Capture(image: thumbnail, file: file)
        captureOrder.removeAll { capturedTabID in capturedTabID == tabID }
        captureOrder.append(tabID)
        while captureOrder.count > Self.maximumThumbnailCount {
            captures[captureOrder.removeFirst()] = nil
        }
    }

    /// Lets go of the thumbnails of tabs that were closed, and of tabs that show another file
    /// than the one pictured, as after following a link or going back in the tab.
    func keepThumbnails(of tabs: [WorkspaceTab]) {
        let shownFiles = Dictionary(tabs.map { tab in (tab.id, tab.path) }, uniquingKeysWith: { firstFile, _ in firstFile })
        captures = captures.filter { tabID, capture in shownFiles[tabID].map { shownFile in shownFile == capture.file } ?? false }
        captureOrder.removeAll { capturedTabID in captures[capturedTabID] == nil }
    }

    func removeAllThumbnails() {
        captures.removeAll()
        captureOrder.removeAll()
    }

    // MARK: Capturing

    func register(_ area: DocumentAreaView, forGroup groupID: UUID) {
        var areas = documentAreas[groupID, default: []].filter { registered in registered.view != nil }
        if !areas.contains(where: { registered in registered.view === area }) { areas.append(WeakDocumentArea(view: area)) }
        documentAreas[groupID] = areas
    }

    func unregister(_ area: DocumentAreaView, forGroup groupID: UUID) {
        let areas = documentAreas[groupID, default: []].filter { registered in registered.view != nil && registered.view !== area }
        documentAreas[groupID] = areas.isEmpty ? nil : areas
    }

    /// The side's document area on screen, the newest when there are two.
    private func documentArea(ofGroup groupID: UUID) -> DocumentAreaView? {
        documentAreas[groupID]?.last { registered in registered.view?.window != nil }?.view
    }

    /// The shape of a side's document area, its width over its height, while it is on screen.
    func aspectRatio(ofGroup groupID: UUID) -> CGFloat? {
        guard let area = documentArea(ofGroup: groupID), area.bounds.height >= 1 else { return nil }
        return area.bounds.width / area.bounds.height
    }

    #if canImport(UIKit)
    /// Where a side's document area is in its window, while it is on screen.
    func frame(ofGroup groupID: UUID) -> CGRect? {
        guard let area = documentArea(ofGroup: groupID), area.bounds.width >= 1, area.bounds.height >= 1 else { return nil }
        return area.convert(area.bounds, to: nil)
    }
    #endif

    /// Whether the window of a side's document area is being touched, by a finger or the Pencil, or still scrolls or
    /// zooms from a touch: work that holds the main thread would show then as a stutter.
    func isTouched(inGroup groupID: UUID) -> Bool {
        guard let window = documentArea(ofGroup: groupID)?.window else { return false }
        #if canImport(UIKit)
        return Self.isTouched(window)
        #else
        return NSEvent.pressedMouseButtons != 0 || window.inLiveResize
        #endif
    }

    #if canImport(UIKit)
    static func isTouched(_ view: UIView) -> Bool {
        if view.isHidden { return false }
        if let scrollView = view as? UIScrollView,
           scrollView.isTracking || scrollView.isDecelerating || scrollView.isZooming || scrollView.isZoomBouncing { return true }
        let isUnderAFinger = view.gestureRecognizers?.contains { recognizer in
            recognizer.numberOfTouches > 0 && !(recognizer is UIHoverGestureRecognizer)
        }
        if isUnderAFinger == true { return true }
        return view.subviews.contains(where: isTouched)
    }
    #endif

    /// Captures the active tab of every side on screen, as the overview opens. A stacked
    /// side shows several tabs at once, so none of them is captured.
    func captureShownTabs(in layout: TabLayout) {
        for group in layout.groups where !group.isStacked {
            captureActiveTab(ofGroup: group.id, tabID: group.activeTabID, showing: group.activeTab.path)
        }
    }

    /// Captures what a side's document area shows, for the tab it shows.
    @discardableResult
    func captureActiveTab(ofGroup groupID: UUID, tabID: UUID, showing file: VaultPath?) -> Bool {
        guard let area = documentArea(ofGroup: groupID), let thumbnail = Self.thumbnail(of: area) else { return false }
        store(thumbnail, for: tabID, showing: file)
        #if canImport(UIKit)
        keepSmaller(thumbnail, of: tabID)
        #endif
        return true
    }

    #if canImport(UIKit)
    /// Puts the picture as small as it is kept in the place of the one read from the screen, which a card shows meanwhile.
    private func keepSmaller(_ picture: CGImage, of tabID: UUID) {
        shrinkingTasks[tabID]?.cancel()
        shrinkingTasks[tabID] = Task { [weak self] in
            let smallerPicture = await Self.keptPicture(of: picture)
            guard !Task.isCancelled, let self else { return }
            shrinkingTasks[tabID] = nil
            // Another picture took its place meanwhile, or its tab was closed.
            guard let smallerPicture, let capture = captures[tabID], capture.image === picture else { return }
            captures[tabID] = Capture(image: smallerPicture, file: capture.file)
        }
    }

    /// The picture with its longer side at most `longestSidePixels`, in the four bytes a pixel the screen shows; UIKit's own
    /// has eight.
    @concurrent
    nonisolated static func keptPicture(of picture: CGImage) async -> CGImage? {
        let scale = min(1, longestSidePixels / CGFloat(max(picture.width, picture.height)))
        let width = max(1, Int((CGFloat(picture.width) * scale).rounded())), height = max(1, Int((CGFloat(picture.height) * scale).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
    #endif

    /// What is on screen over the view's frame, at the scale that makes its longer side `longestSidePixels` at most on the
    /// Mac, and `longestSideReadPixels` on the iPhone and the iPad, where `keepSmaller` does the rest.
    static func thumbnail(of area: DocumentAreaView) -> CGImage? {
        #if canImport(UIKit)
        guard let window = area.window, !area.isHidden else { return nil }
        // The window's content alone: UIKit puts a context menu, and the dimming behind it,
        // over the content in the window itself, and they are not part of the page.
        let content: UIView = window.rootViewController?.view ?? window
        let frame = area.convert(area.bounds, to: content)
        guard frame.width >= 1, frame.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(area.traitCollection.displayScale, longestSideReadPixels / max(frame.width, frame.height))
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: frame.size, format: format)
        // What the screen shows: afterScreenUpdates false takes the frame already drawn,
        // without laying the window out again.
        let image = renderer.image { context in
            // Reads as many of the screen's pixels as it draws. The averaging that keeps text clean follows in `keptPicture`.
            context.cgContext.interpolationQuality = .low
            content.drawHierarchy(in: CGRect(origin: CGPoint(x: -frame.minX, y: -frame.minY), size: content.bounds.size), afterScreenUpdates: false)
        }
        return image.cgImage
        #else
        guard let window = area.window, let contentView = window.contentView, let layer = contentView.layer,
              !area.isHiddenOrHasHiddenAncestor else { return nil }
        // What just closed is not in the picture, as the list a slash command was chosen from. Text that was styled again
        // has empty layers until the window draws, and drawing the layers one by one leaves them empty.
        contentView.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let frame = area.convert(area.bounds, to: contentView)
        guard frame.width >= 1, frame.height >= 1 else { return nil }
        let scale = min(window.backingScaleFactor, longestSidePixels / max(frame.width, frame.height))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int((frame.width * scale).rounded()), height: Int((frame.height * scale).rounded()),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        // The layers as they are drawn, which costs about half as much as drawing the views
        // again with `cacheDisplay`. A material or Liquid Glass does not render this way. The
        // content view is flipped, so the thumbnail is too, with the area's top left at its origin.
        context.scaleBy(x: scale, y: scale)
        if contentView.isFlipped {
            context.translateBy(x: 0, y: frame.height)
            context.scaleBy(x: 1, y: -1)
        }
        context.translateBy(x: -frame.minX, y: -frame.minY)
        layer.render(in: context)
        return context.makeImage()
        #endif
    }
}

private struct WeakDocumentArea {
    weak var view: DocumentAreaView?
}

/// The view behind a side's document, whose frame is what `TabThumbnails` captures. It takes
/// no touches or clicks.
#if canImport(UIKit)
final class DocumentAreaView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}
#else
final class DocumentAreaView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif

/// Marks a side's document area for `TabThumbnails`.
@MainActor
struct TabThumbnailArea {
    let groupID: UUID
    let thumbnails: TabThumbnails

    @MainActor
    final class Coordinator {
        var groupID: UUID
        let thumbnails: TabThumbnails
        init(groupID: UUID, thumbnails: TabThumbnails) { self.groupID = groupID; self.thumbnails = thumbnails }
    }

    func makeCoordinator() -> Coordinator { Coordinator(groupID: groupID, thumbnails: thumbnails) }

    private func update(_ area: DocumentAreaView, coordinator: Coordinator) {
        if coordinator.groupID != groupID {
            coordinator.thumbnails.unregister(area, forGroup: coordinator.groupID)
            coordinator.groupID = groupID
        }
        thumbnails.register(area, forGroup: groupID)
    }
}

#if canImport(UIKit)
extension TabThumbnailArea: UIViewRepresentable {
    func makeUIView(context: Context) -> DocumentAreaView {
        let area = DocumentAreaView()
        area.isUserInteractionEnabled = false
        thumbnails.register(area, forGroup: groupID)
        return area
    }

    func updateUIView(_ area: DocumentAreaView, context: Context) { update(area, coordinator: context.coordinator) }

    static func dismantleUIView(_ area: DocumentAreaView, coordinator: Coordinator) {
        coordinator.thumbnails.unregister(area, forGroup: coordinator.groupID)
    }
}
#else
extension TabThumbnailArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DocumentAreaView {
        let area = DocumentAreaView()
        thumbnails.register(area, forGroup: groupID)
        return area
    }

    func updateNSView(_ area: DocumentAreaView, context: Context) { update(area, coordinator: context.coordinator) }

    static func dismantleNSView(_ area: DocumentAreaView, coordinator: Coordinator) {
        coordinator.thumbnails.unregister(area, forGroup: coordinator.groupID)
    }
}
#endif
