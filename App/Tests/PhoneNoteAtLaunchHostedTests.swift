/**
 * File: PhoneNoteAtLaunchHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A note opened as an iPhone's window comes up, as a link that launches Graphite opens one, stays in front
 *              of the file list, which the window asks for at that moment as well.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Run on the iPhone simulator, whose split view is one stack; on an iPad each test returns. The vault is made up;
/// nothing here plays sound.
@MainActor
final class PhoneNoteAtLaunchHostedTests: XCTestCase {
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// What the small window below shows, and what became of its requests for the list.
    @Observable
    final class RequestModel {
        var column = NavigationSplitViewColumn.detail
        var request = 0
        var isFileListAsked = true
        @ObservationIgnored let columnStack = CompactColumnStack()
        @ObservationIgnored var askedCount = 0
        @ObservationIgnored var arrivalCount = 0
    }

    private struct ListAndNote: View {
        @Bindable var model: RequestModel

        var body: some View {
            NavigationSplitView(preferredCompactColumn: $model.column) { Text(verbatim: "The list") } detail: {
                Text(verbatim: "The note").background {
                    CompactFileListReveal(request: model.request, columnStack: model.columnStack, isFileListAsked: {
                        model.askedCount += 1
                        return model.isFileListAsked
                    }, fileListInFront: { model.arrivalCount += 1 })
                }
            }
        }
    }

    private func show(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        return window
    }

    private func stack(below controller: UIViewController) -> UINavigationController? {
        if let stack = controller as? UINavigationController, stack.parent is UISplitViewController { return stack }
        return controller.children.lazy.map { child in self.stack(below: child) }.first { found in found != nil } ?? nil
    }

    /// HUNT-1190: the window comes up with nothing open and asks for its file list; the note opened at that moment slid in
    /// and was taken away again. Several launches, as the request is met sooner or later from one to the next.
    func testANoteOpenedAsTheWindowComesUpStaysInFront() async throws {
        guard isPhone else { return }
        let note = try VaultPath("First.md")
        let vault = try TemporaryVault.make(prefix: "PhoneNoteAtLaunch", files: ["First.md": "# First\n\nThe note a link opens.\n"], for: self).root
        for (launch, frames) in [0, 0, 1, 4, 14].enumerated() {
            let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
            try await workspace.openFolderAsVault(vault)
            let window = try show(GraphiteRootView(workspace: workspace))
            window.layoutIfNeeded()
            if frames > 0 { _ = await FrameRecorder.record { frame in frame < frames } }
            await workspace.open(note)
            // Longer than the note's slide and the one that took it away.
            _ = await FrameRecorder.record { frame in frame < 90 }
            XCTAssertNotNil(ReleaseVaultViews.noteTextView(in: window), "Launch \(launch + 1), \(frames) frames after the window: the note is in front of the list.")
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    /// The request itself: made while the list was wanted, met after a note was asked for instead.
    func testARequestForTheListIsDroppedOnceANoteIsAskedForInstead() async throws {
        guard isPhone else { return }
        let model = RequestModel()
        let controller = try XCTUnwrap(show(ListAndNote(model: model)).rootViewController)
        try await waitUntil("the note in front of the list", timeoutSeconds: 10) { self.stack(below: controller)?.viewControllers.count == 2 }

        model.isFileListAsked = false
        model.request += 1
        try await waitUntil("the request met", timeoutSeconds: 10) { model.askedCount == 1 }
        XCTAssertEqual(stack(below: controller)?.viewControllers.count, 2, "The note stays in front.")
        XCTAssertEqual(model.arrivalCount, 0)

        model.isFileListAsked = true
        model.request += 1
        try await waitUntil("the list in front", timeoutSeconds: 10) { model.arrivalCount == 1 }
        XCTAssertEqual(stack(below: controller)?.viewControllers.count, 1, "A request still wanted takes the note off.")
    }
}
#endif
