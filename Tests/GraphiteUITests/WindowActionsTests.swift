/**
 * File: WindowActionsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The actions a window hands to its views compare equal while they do and show the same, so an update of the
 *              window leaves the views that only read them alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class WindowActionsTests: XCTestCase {
    func testTheLibrarysActionsDifferOnlyWhenTheirRowLooksDifferent() {
        XCTAssertEqual(libraryActions(canGoBack: false), libraryActions(canGoBack: false))
        XCTAssertNotEqual(libraryActions(canGoBack: false), libraryActions(canGoBack: true), "Back lights up.")
        XCTAssertNotEqual(libraryActions(canGoBack: false), libraryActions(canGoBack: false, offersRecording: true), "The recording control appears.")
        XCTAssertNotEqual(libraryActions(canGoBack: false), LibraryWindowActions(showSearch: {}, showSettings: {}, showVaults: {}, navigationControls: nil),
                          "The window took its navigation bar back.")
    }

    func testAnUpdateOfTheWindowLeavesTheViewsAloneThatOnlyReadItsActions() async throws {
        #if os(macOS)
        let counts = EvaluationCounts()
        let hosted = hostInWindow(ActionsOfAWindow(counts: counts))
        try await waitUntil("the window shows its documents") { hosted.layoutSubtreeIfNeeded(); return counts.documents > 0 && counts.menus > 0 }

        // SwiftUI learns how to compare a view's values in the background, so its first updates still reach every view.
        try await waitUntil("an update of the window reaches neither the documents nor the menu") {
            let (documentsBefore, menusBefore) = (counts.documents, counts.menus)
            counts.update += 1
            hosted.layoutSubtreeIfNeeded()
            return counts.lastUpdateShown == counts.update && counts.documents == documentsBefore && counts.menus == menusBefore
        }
        #endif
    }

    /// A view that did not update keeps the action it was handed first, which must still act on what is in front now.
    func testAnActionKeptFromAnEarlierUpdateActsOnWhatIsInFrontNow() async throws {
        #if os(macOS)
        let front = FrontFile()
        let hosted = hostInWindow(WindowWithAFileInFront(front: front))
        try await waitUntil("the window handed its action down") { hosted.layoutSubtreeIfNeeded(); return front.firstAction != nil }

        front.name = "Second.md"
        try await waitUntil("the window shows the second file") { hosted.layoutSubtreeIfNeeded(); return front.shownChangeCount == 1 }
        front.firstAction?()

        XCTAssertEqual(front.actedOn, "Second.md after 1 change")
        #endif
    }

    #if os(macOS)
    private func hostInWindow(_ view: some View) -> NSView {
        let hosted = NSHostingView(rootView: view)
        hosted.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        let window = NSWindow(contentRect: hosted.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosted
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.contentView = nil; window.orderOut(nil) }
        return hosted
    }
    #endif

    private func libraryActions(canGoBack: Bool, offersRecording: Bool = false) -> LibraryWindowActions {
        let controls = LibraryNavigationControls(goBack: {}, goForward: {}, canGoBack: canGoBack, canGoForward: false,
                                                 recordingControl: offersRecording ? AnyView(Text(verbatim: "Record")) : nil)
        return LibraryWindowActions(showSearch: {}, showSettings: {}, showVaults: {}, navigationControls: controls)
    }
}

#if os(macOS)
import AppKit

/// How often the views of `ActionsOfAWindow` were evaluated.
@MainActor @Observable
private final class EvaluationCounts {
    var update = 0
    @ObservationIgnored var lastUpdateShown = 0
    @ObservationIgnored var documents = 0
    @ObservationIgnored var menus = 0
}

/// A window whose every update makes its actions again, as `GraphiteRootView` does.
private struct ActionsOfAWindow: View {
    let counts: EvaluationCounts
    @State private var shownCount = 0

    var body: some View {
        counts.lastUpdateShown = counts.update
        return VStack {
            DocumentsReader(counts: counts, showQuickSwitcher: { shownCount += 1 })
            MenuReader(counts: counts)
        }
        .environment(\.workspaceMoreMenuActions, WorkspaceMoreMenuActions(showQuickSwitcher: { shownCount += 1 }, showCommandPalette: { shownCount += 1 },
                                                                          toggleFocusMode: { shownCount += 1 }))
    }
}

private struct DocumentsReader: View {
    let counts: EvaluationCounts
    @UnchangingAction var showQuickSwitcher: () -> Void

    var body: some View {
        counts.documents += 1
        return Button("Find", action: showQuickSwitcher)
    }
}

private struct MenuReader: View {
    let counts: EvaluationCounts
    @Environment(\.workspaceMoreMenuActions) private var actions

    var body: some View {
        counts.menus += 1
        return Text(verbatim: actions == nil ? "None" : "More")
    }
}

@MainActor @Observable
private final class FrontFile {
    var name = "First.md"
    @ObservationIgnored var shownChangeCount = 0
    @ObservationIgnored var firstAction: (() -> Void)?
    @ObservationIgnored var actedOn: String?
}

private struct WindowWithAFileInFront: View {
    let front: FrontFile
    @State private var changeCount = 0

    var body: some View {
        front.shownChangeCount = changeCount
        return FirstActionKeeper(front: front, showFile: { front.actedOn = "\(front.name) after \(changeCount) change" })
            .onChange(of: front.name) { changeCount += 1 }
    }
}

private struct FirstActionKeeper: View {
    let front: FrontFile
    @UnchangingAction var showFile: () -> Void

    var body: some View {
        if front.firstAction == nil { front.firstAction = showFile }
        return Button("Show", action: showFile)
    }
}
#endif
