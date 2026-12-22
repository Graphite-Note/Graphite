/**
 * File: TouchPolishHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Small answers to a touch on the iPhone and the iPad: a vault opened from the list is felt, Link to Note has
 *              the cursor and never says "No Results" early, and a tab's loading cover comes late and fades away.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class TouchPolishHostedTests: SettingsHostedTestCase {
    private func attachScreenshot(named name: String) {
        guard let window else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: A vault opened

    func testAVaultOpenedFromTheListIsFelt() async throws {
        let first = try TemporaryVault.make(prefix: "TouchPolishAlpha", files: ["A.md": "a"], for: self).root
        let second = try TemporaryVault.make(prefix: "TouchPolishBeta", files: ["B.md": "b"], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(first)
        try await workspace.openFolderAsVault(second)
        var commitCount = 0
        workspace.commitFeedback = CommitFeedback { commitCount += 1 }
        let controller = try host(NavigationStack { VaultManagerView(workspace: workspace) })

        let row = try await element(in: controller, "the first vault's row") { object in
            object.accessibilityLabel?.hasPrefix(first.lastPathComponent) == true && object.accessibilityTraits.contains(.button)
        }
        XCTAssertEqual(commitCount, 0)
        await follow(row)
        try await waitUntil("the opened vault is felt", timeoutSeconds: 10) { commitCount == 1 }
    }

    // MARK: Rename

    func testRenameOpensWithTheWholeNameSelected() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "TouchPolishRename", files: ["Garden plan.md": "beds"], for: self).root)
        _ = try host(Color.clear.modifier(FileManagementPresentation(workspace: workspace)))
        let window = try XCTUnwrap(window)
        func fields(in view: UIView) -> [UITextField] {
            ((view as? UITextField).map { field in [field] } ?? []) + view.subviews.flatMap { subview in fields(in: subview) }
        }
        workspace.fileSheet = .rename(try VaultPath("Garden plan.md"))
        try await waitUntil("the name's field has the keyboard", timeoutSeconds: 10) { fields(in: window).contains { field in field.isFirstResponder } }
        let field = try XCTUnwrap(fields(in: window).first { field in field.isFirstResponder })
        try await waitUntil("the whole name is selected, without its extension", timeoutSeconds: 5) {
            field.selectedTextRange.flatMap { range in field.text(in: range) } == "Garden plan"
        }
    }

    // MARK: Link to Note

    /// A search that answers only when the test lets it.
    @MainActor private final class HeldSearch {
        private(set) var waiting: [CheckedContinuation<[VaultPath], Never>] = []
        func search() async -> [VaultPath] { await withCheckedContinuation { continuation in waiting.append(continuation) } }
        func answer(_ paths: [VaultPath]) { waiting.forEach { continuation in continuation.resume(returning: paths) }; waiting = [] }
    }

    private struct PickerSheetHost: View {
        let picker: NoteLinkPicker
        @State private var isShown = true
        var body: some View { Color.clear.sheet(isPresented: $isShown) { picker } }
    }

    func testLinkToNoteHasTheCursorAndSaysNothingIsFoundOnlyOnceASearchHasAnswered() async throws {
        let held = HeldSearch()
        let path = try VaultPath("Lectures/Sampling.md")
        let picker = NoteLinkPicker(search: { _ in await held.search() }, displayName: { path in path.name },
                                    choose: { _ in }, reportError: { error in XCTFail("\(error)") })
        let controller = try host(PickerSheetHost(picker: picker))
        try await waitUntil("the first search is asked for") { !held.waiting.isEmpty }

        try await waitUntil("the search field has the cursor", timeoutSeconds: 5) {
            guard let window = controller.presentedViewController?.view.window else { return false }
            return self.textFields(in: window).contains { field in field.placeholder == "Find a note" && field.isFirstResponder }
        }
        func isShown(_ words: String) -> Bool { find(in: controller) { object in object.accessibilityLabel?.contains(words) == true } != nil }
        try await expectThroughout(seconds: 0.5, "nothing is claimed while the vault is searched") { !isShown("No Results") && !isShown("No Notes") }
        attachScreenshot(named: "Link to Note while searching")

        held.answer([path])
        _ = try await element(in: controller, "the found note") { object in object.accessibilityLabel?.contains("Sampling") == true }
        attachScreenshot(named: "Link to Note with its note")
    }

    // MARK: A tab still loading

    @Observable fileprivate final class Loading { var isLoading = true }

    private struct CoverHost: View {
        let model: Loading
        var body: some View { Color.green.overlay { TabLoadingCover(isLoading: model.isLoading) } }
    }

    private func spinners(in view: UIView) -> [UIActivityIndicatorView] {
        (view as? UIActivityIndicatorView).map { spinner in [spinner] } ?? view.subviews.flatMap(spinners)
    }

    /// The least opaque that the view or a view around it is drawn at this moment.
    private func drawnOpacity(of view: UIView) -> Float {
        var opacity: Float = 1
        var layer: CALayer? = view.layer
        while let current = layer {
            opacity = min(opacity, (current.presentation() ?? current).opacity)
            layer = current.superlayer
        }
        return opacity
    }

    func testATabsLoadingCoverComesOnlyAfterAMomentAndFadesAway() async throws {
        let model = Loading()
        let controller = try host(CoverHost(model: model), size: CGSize(width: 400, height: 500))
        try await expectThroughout(seconds: DelayedAppearance.delaySeconds / 2, "a file that loads at once has no cover") {
            spinners(in: controller.view).isEmpty
        }
        try await waitUntil("the cover comes") { !spinners(in: controller.view).isEmpty }
        let spinner = try XCTUnwrap(spinners(in: controller.view).first)
        try await waitUntil("the cover is opaque") { drawnOpacity(of: spinner) == 1 }

        model.isLoading = false
        var opacitiesOnTheWay: [Float] = []
        try await waitUntil("the cover is gone", timeoutSeconds: 5, pollingIntervalSeconds: 0.008) {
            let opacity = drawnOpacity(of: spinner)
            if opacity > 0.02 && opacity < 0.98 && spinner.window != nil { opacitiesOnTheWay.append(opacity) }
            return spinner.window == nil
        }
        XCTAssertFalse(opacitiesOnTheWay.isEmpty, "The cover fades away, a cut has no pictures on the way.")
    }
}
#endif
