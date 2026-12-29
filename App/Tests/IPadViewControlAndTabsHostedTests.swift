/**
 * File: IPadViewControlAndTabsHostedTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: The iPad's window bar and tab bar in a real window: a note's three views in the bar and no Write toggle,
 *              in landscape, in portrait and at the largest text size; Live Preview chosen without the keyboard; tabs
 *              read as buttons with their place and chosen by their button; a tab's preview showing its note; and the Write
 *              toggle's glyph of a PDF and of a canvas; and what the window answers iPadOS as a trackpad's pointer moves
 *              over a tab or the bar's view segment, a region of that control with the highlight.
 *              Synthesized touches do not reach SwiftUI buttons, so the lift itself is not driven here.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 28/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import ObjectiveC
import GraphiteCore
@testable import GraphiteUI

/// The whole window at an iPad's sizes, read through the accessibility tree as VoiceOver reads it. Needs an iPad
/// simulator: a phone shows its own bar. Nothing plays sound or shows anything on a screen a person looks at.
@MainActor
final class IPadViewControlAndTabsHostedTests: SettingsHostedTestCase {
    private static let landscape = CGSize(width: 1194, height: 834)
    private static let portrait = CGSize(width: 834, height: 1194)

    /// The notes open in tabs, the last one in use. On a phone the tests return at once: it shows its own bar.
    private func openNotes(_ names: [String]) async throws -> WorkspaceModel {
        var files: [String: String] = [:]
        for name in names { files["\(name).md"] = "# \(name)\n\nText of \(name).\n" }
        let vault = try TemporaryVault.make(prefix: "IPadViewControl", files: files, for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        for (position, name) in names.enumerated() {
            await workspace.open(try VaultPath("\(name).md"), placement: position == 0 ? .currentTab : .newTab)
        }
        return workspace
    }

    private func identifier(of object: NSObject) -> String? {
        (object as? UIAccessibilityIdentification)?.accessibilityIdentifier
    }

    /// The bar's segment, a button named after its view: the bar's bridge keeps SwiftUI's labels and traits but not
    /// its identifiers. The window bar's trailing group is read view by view, as it hides from the plain walk.
    private func segment(_ title: String, marked: Bool = false, in controller: UIViewController) async throws -> NSObject {
        let isSegment: (NSObject) -> Bool = { object in
            object.accessibilityLabel == title && object.accessibilityTraits.contains(.button)
                && (!marked || object.accessibilityTraits.contains(.selected))
        }
        var found: NSObject?
        try await waitUntil("the \(title) segment", timeoutSeconds: 10) {
            found = self.find(in: controller, matching: isSegment)
                ?? self.navigationBarViews(in: controller.view).lazy.flatMap(self.accessibilityElements).first(where: isSegment)
            return found != nil
        }
        if found == nil { attachWhatIsOnScreen(in: controller, named: "the \(title) segment") }
        return try XCTUnwrap(found)
    }

    /// Every view inside the window's navigation bars.
    private func navigationBarViews(in view: UIView) -> [UIView] {
        if view is UINavigationBar { return allViews(in: view) }
        return view.subviews.flatMap(navigationBarViews)
    }

    private func allViews(in view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(allViews)
    }

    private func attachScreenshot(named name: String) {
        guard let window else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func requireThreeViewsAndNoWriteToggle(in controller: UIViewController, _ situation: String) async throws {
        for title in ["Reading", "Live Preview", "Source"] {
            let shown = try await segment(title, in: controller)
            XCTAssertTrue(window?.bounds.intersects(shown.accessibilityFrame) ?? false, "\(title) is on the screen \(situation).")
        }
        let writeToggle = find(in: controller) { object in self.identifier(of: object) == "documentModePicker" || object.accessibilityLabel == "Write" }
        XCTAssertNil(writeToggle, "No Write toggle \(situation).")
    }

    // MARK: The view control

    func testANoteShowsItsThreeViewsAndNoWriteToggleInLandscapeAndPortrait() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1"])
        for (size, situation) in [(Self.landscape, "in landscape"), (Self.portrait, "in portrait")] {
            let controller = try host(GraphiteRootView(workspace: workspace), size: size, horizontalSizeClass: .regular)
            try await requireThreeViewsAndNoWriteToggle(in: controller, situation)
            attachScreenshot(named: "Window bar \(situation)")
        }
    }

    func testAtTheLargestTextSizeTheThreeViewsStayInTheBar() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1"])
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.portrait, horizontalSizeClass: .regular)
        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try await requireThreeViewsAndNoWriteToggle(in: controller, "at the largest text size")
        attachScreenshot(named: "Window bar in portrait at the largest text size")
    }

    func testChoosingLivePreviewFromReadingRaisesNoKeyboard() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1"])
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .reading
        // The window opens on the note being read, so the bar's control is drawn marking Reading.
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.landscape, horizontalSizeClass: .regular)
        _ = try await segment("Reading", marked: true, in: controller)
        await follow(try await segment("Live Preview", in: controller))
        try await waitUntil("the note shows Live Preview") { session.viewMode == .livePreview }
        let window = try XCTUnwrap(self.window)
        try await waitUntil("the note's editor is on screen") { self.textViews(in: window).contains { textView in textView.window != nil } }
        // The editor takes the keyboard, when asked, on the main queue's next turn after it is shown.
        await withCheckedContinuation { continuation in DispatchQueue.main.async { DispatchQueue.main.async { continuation.resume() } } }
        XCTAssertFalse(textViews(in: window).contains { textView in textView.isFirstResponder }, "Choosing a view brings up no keyboard.")
    }

    // MARK: Tabs

    private func tabs(in controller: UIViewController) -> [NSObject] {
        accessibilityElements(in: controller.view).filter { object in (object.accessibilityLabel ?? "").contains(", tab, ") }
    }

    func testEveryTabIsAButtonReadWithItsPlaceAndTheTabInUseIsSelected() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1", "Week 2"])
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.landscape, horizontalSizeClass: .regular)
        let titles = workspace.layout.focusedGroup.tabs.map(workspace.title(ofTab:))
        XCTAssertEqual(titles.count, 2)
        let first = try await element(in: controller, "the first tab") { object in object.accessibilityLabel == "\(titles[0]), tab, 1 of 2" }
        let second = try await element(in: controller, "the second tab") { object in object.accessibilityLabel == "\(titles[1]), tab, 2 of 2" }
        XCTAssertTrue(first.accessibilityTraits.contains(.button))
        XCTAssertTrue(second.accessibilityTraits.contains(.button))
        XCTAssertTrue(second.accessibilityTraits.contains(.selected), "The tab opened last is in use.")
        XCTAssertFalse(first.accessibilityTraits.contains(.selected))
        XCTAssertTrue((first.accessibilityCustomActions ?? []).map(\.name).contains("Close"), "Each tab can be closed by VoiceOver.")
        XCTAssertEqual(tabs(in: controller).count, 2, "One element a tab, its close button not one of its own.")

        XCTAssertTrue(first.accessibilityActivate(), "VoiceOver's and Full Keyboard Access's press choose the tab.")
        try await waitUntil("the first tab is in use") { workspace.layout.focusedGroup.activeTab.path?.rawValue == "Week 1.md" }
    }

    // MARK: The toolbar's edge

    /// The toolbar's background and the line under it reach the window's right edge (HUNT-2010): they ended where the row of tabs
    /// does, in the middle of the toolbar's buttons. Read from the window's pixels, beside the row's end and at the window's edge.
    func testTheToolbarsBackgroundAndTheLineUnderItReachTheRightEdge() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1"])
        for (size, situation) in [(Self.landscape, "in landscape"), (Self.portrait, "in portrait")] {
            for style in [UIUserInterfaceStyle.light, .dark] {
                let controller = try host(GraphiteRootView(workspace: workspace), size: size, horizontalSizeClass: .regular)
                let window = try XCTUnwrap(self.window)
                window.overrideUserInterfaceStyle = style
                _ = try await element(in: controller, "the note's tab") { object in object.accessibilityLabel == "Week 1, tab, 1 of 1" }
                let toolbar = try XCTUnwrap(allViews(in: window).compactMap { view in view as? UINavigationBar }
                    .max { first, second in first.convert(first.bounds, to: window).maxX < second.convert(second.bounds, to: window).maxX })
                let toolbarBottom = toolbar.convert(toolbar.bounds, to: window).maxY
                // Left of the tab's end nothing but the row of tabs lies under the toolbar; at the right edge, the row's buttons.
                let columns = [size.width * 0.6, size.width - 3]
                var brightness: [[CGFloat]] = []
                try await waitUntil("a line under the toolbar \(situation)", timeoutSeconds: 5) {
                    brightness = self.brightness(ofColumns: columns, from: toolbarBottom - 4, to: toolbarBottom + 4, in: window)
                    return brightness[0].max()! - brightness[0].min()! > 0.04
                }
                attachScreenshot(named: "Toolbar's edge \(situation), \(style == .dark ? "dark" : "light")")
                // Before iOS 27 the shadow of the toolbar's glass falls on the edge too, up to 0.024 dark; the line is 0.1.
                let accuracy: CGFloat = if #available(iOS 27, *) { 0.012 } else { 0.03 }
                for (besideTheRow, atTheEdge) in zip(brightness[0], brightness[1]) {
                    XCTAssertEqual(besideTheRow, atTheEdge, accuracy: accuracy, "The toolbar's edge differs at the window's right edge \(situation).")
                }
            }
        }
    }

    /// How bright the window's pixels are down each column of points, between two heights.
    private func brightness(ofColumns columns: [CGFloat], from top: CGFloat, to bottom: CGFloat, in window: UIWindow) -> [[CGFloat]] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard let image = picture.cgImage else { return columns.map { _ in [0] } }
        let rows = Int(top * format.scale)..<Int(bottom * format.scale)
        return columns.map { column in
            rows.map { row in
                var pixel: [UInt8] = [0, 0, 0, 0]
                let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: -(column * format.scale).rounded(), y: CGFloat(row + 1 - image.height),
                                                width: CGFloat(image.width), height: CGFloat(image.height)))
                return CGFloat(pixel[1]) / 255
            }
        }
    }

    // MARK: The pointer

    /// What iPadOS asks as a trackpad's pointer moves over a tab and over the bar's view segment: the pointer
    /// interaction under the pointer answers with a region of that control, not of the window, and the highlight for
    /// it, which UIKit then draws. The simulator's pointer draws no effect, so the
    /// question is asked here as UIKit asks it.
    func testThePointerOverATabOrTheBarsViewSegmentIsGivenThatControlsRegionWithTheHighlight() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1", "Week 2"])
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.landscape, horizontalSizeClass: .regular)
        let titles = workspace.layout.focusedGroup.tabs.map(workspace.title(ofTab:))
        let firstTab = try await element(in: controller, "the first tab") { object in object.accessibilityLabel == "\(titles[0]), tab, 1 of 2" }
        let liveSegment = try await segment("Live Preview", in: controller)
        let window = try XCTUnwrap(self.window)
        for (name, control) in [("the first tab", firstTab), ("the Live Preview segment", liveSegment)] {
            let frame = window.convert(control.accessibilityFrame, from: window.screen.coordinateSpace)
            let point = CGPoint(x: frame.midX, y: frame.midY)
            let answer = try XCTUnwrap(try pointerAnswer(at: point, in: window), "No pointer interaction answers over \(name) at \(point).")
            XCTAssertTrue(answer.regionInWindow.insetBy(dx: -1, dy: -1).contains(point), "The region of \(name) lies under the pointer: \(answer.regionInWindow)")
            XCTAssertLessThan(answer.regionInWindow.width * answer.regionInWindow.height, 4 * frame.width * frame.height,
                              "The region is \(name)'s own, \(frame), not a larger view's: \(answer.regionInWindow)")
            XCTAssertTrue(answer.effectName.contains("Highlight"), "The pointer lights \(name): \(answer.effectName)")
        }
    }

    /// The region and style of the first enabled pointer interaction, from the view under `point` up, that answers for it.
    private func pointerAnswer(at point: CGPoint, in window: UIWindow) throws -> (regionInWindow: CGRect, effectName: String)? {
        var view = window.hitTest(point, with: nil)
        while let candidate = view {
            for interaction in candidate.interactions.compactMap({ interaction in interaction as? UIPointerInteraction }) where interaction.isEnabled {
                guard let delegate = interaction.delegate else { continue }
                let request = try pointerRegionRequest(at: candidate.convert(point, from: window))
                guard let region = delegate.pointerInteraction?(interaction, regionFor: request, defaultRegion: UIPointerRegion(rect: candidate.bounds)) else { continue }
                let style = delegate.pointerInteraction?(interaction, styleFor: region)
                return (candidate.convert(region.rect, to: window), style.map(effectName(of:)) ?? "no style")
            }
            view = candidate.superview
        }
        return nil
    }

    /// The question UIKit asks as the pointer moves, which UIKit alone makes: its location is set where UIKit keeps it.
    private func pointerRegionRequest(at location: CGPoint) throws -> UIPointerRegionRequest {
        let requestClass: AnyClass = try XCTUnwrap(NSClassFromString("UIPointerRegionRequest"))
        guard class_getInstanceVariable(requestClass, "_location") != nil, let objectClass = requestClass as? NSObject.Type else {
            throw NSError(domain: "UIPointerRegionRequest", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No _location among \(instanceVariableNames(of: requestClass))"])
        }
        let request = objectClass.init()
        request.setValue(NSValue(cgPoint: location), forKey: "location")
        return try XCTUnwrap(request as? UIPointerRegionRequest)
    }

    /// The class of a pointer style's effect, as `UIPointerHighlightEffect`.
    private func effectName(of style: UIPointerStyle) -> String {
        for name in ["_pointerEffect", "_effect"] {
            if let instanceVariable = class_getInstanceVariable(type(of: style), name), let effect = object_getIvar(style, instanceVariable) {
                return String(describing: type(of: effect as AnyObject))
            }
        }
        return "\(style) with \(instanceVariableNames(of: type(of: style)))"
    }

    private func instanceVariableNames(of objectClass: AnyClass) -> [String] {
        var count: UInt32 = 0
        guard let list = class_copyIvarList(objectClass, &count) else { return [] }
        defer { free(list) }
        return (0..<Int(count)).compactMap { index in ivar_getName(list[index]).map { name in String(cString: name) } }
    }

    func testATabsPreviewShowsItsNote() async throws {
        guard !isPhone else { return }
        let workspace = try await openNotes(["Week 1"])
        let path = try VaultPath("Week 1.md")
        let controller = try host(TabFilePreview(title: "Week 1", path: path) { workspace.linkPreviewReading(at: .large) },
                                  size: TabFilePreview.contentSize)
        _ = try await element(in: controller, "the preview's title") { object in object.accessibilityLabel == "Week 1" }
        _ = try await element(in: controller, "the note's text in the preview") { object in
            (object.accessibilityLabel ?? "").contains("Text of Week 1.")
        }
        attachScreenshot(named: "A tab's preview")
    }

    /// The pencil means ink only: a PDF's Write toggle shows a pencil tip and a canvas's, which holds no ink, a hand on a card.
    func testThePencilTipIsInkAndACanvasShowsAHandOnACard() {
        XCTAssertEqual(DocumentModeToggle.Meaning.ink.symbolName, "pencil.tip.crop.circle")
        XCTAssertEqual(DocumentModeToggle.Meaning.arranging.symbolName, "rectangle.and.hand.point.up.left")
        for meaning in [DocumentModeToggle.Meaning.editing, .ink, .arranging] {
            XCTAssertNotNil(UIImage(systemName: meaning.symbolName), meaning.symbolName)
        }
    }

    private func textViews(in view: UIView) -> [UITextView] {
        (view as? UITextView).map { textView in [textView] } ?? view.subviews.flatMap(textViews)
    }
}
#endif
