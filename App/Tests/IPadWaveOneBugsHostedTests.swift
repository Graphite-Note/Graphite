/**
 * File: IPadWaveOneBugsHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The two bugs of the iPad's first wave (Docs/iPad-UX-todo.md section 1) in a real window: a note opened
 *              by a link on a cold launch, before the vault's index is there, draws its pictures once the index
 *              arrives; with a hardware keyboard the note shows no strip of Graphite's at the screen's bottom.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GameController
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class IPadWaveOneBugsHostedTests: SettingsHostedTestCase {
    private static let landscape = CGSize(width: 1194, height: 834)
    private static let notePath = "Drawings in notes.md"
    private static let pictureHint = "Opens the image to zoom"

    // MARK: A cold launch by a link

    /// Seen 2026-12-04: opening "Drawings in notes" by a link on a cold launch showed "Circuit drawing.png is not in
    /// this vault yet" for pictures in the vault. The launch before indexed the vault; this one opens the note by its
    /// link while the index is still being opened, as the link's handling does at launch.
    func testANoteOpenedByALinkBeforeTheIndexArrivesDrawsItsPicturesOnceItArrives() async throws {
        guard !isPhone else { return }
        let vault = try TemporaryVault.make(prefix: "ColdLaunchEmbeds", files: [
            Self.notePath: "# Drawings in notes\n\nA circuit.\n\n![[Circuit drawing.png]]\n\nAfter the picture.\n",
        ], for: self).root
        let attachments = vault.appendingPathComponent("Attachments")
        try FileManager.default.createDirectory(at: attachments, withIntermediateDirectories: true)
        try Self.pictureData().write(to: attachments.appendingPathComponent("Circuit drawing.png"))
        let note = try VaultPath(Self.notePath)

        // The launch before: the vault indexed, the note its last tab.
        var earlierLaunch: WorkspaceModel? = device.makeWorkspace()
        try await earlierLaunch?.openFolderAsVault(vault)
        await earlierLaunch?.open(note, placement: .currentTab)
        earlierLaunch?.saveTabLayout()
        try await waitUntil("the earlier launch's scan ends") { earlierLaunch?.hasCompletedIndexScan == true }
        earlierLaunch = nil

        // The cold launch, the window already up.
        let workspace = device.makeWorkspace()
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.landscape, horizontalSizeClass: .regular)
        let opening = Task { try await workspace.openFolderAsVault(vault) }
        try await waitUntil("the vault's documents can show", pollingIntervalSeconds: 0.001) { workspace.store != nil }
        let openedBeforeTheIndex = workspace.index == nil
        await workspace.open(note, placement: .currentTab)

        var sawMissing = false
        func lookForMissing() {
            if find(in: controller, matching: { object in (object.accessibilityLabel ?? "").contains("is not in this vault yet") }) != nil { sawMissing = true }
        }
        try await waitUntil("the vault opens", timeoutSeconds: 30, pollingIntervalSeconds: 0.005) {
            lookForMissing()
            return workspace.hasCompletedIndexScan && workspace.index != nil
        }
        _ = try await opening.value
        let picture = try await element(in: controller, "the picture drawn") { object in object.accessibilityHint == Self.pictureHint }
        XCTAssertGreaterThan(picture.accessibilityFrame.height, 20, "The picture is drawn, not a line of text.")
        XCTAssertNil(find(in: controller, matching: { object in (object.accessibilityLabel ?? "").contains("is not in this vault yet") }),
                     "No embed of the note says its file is missing.")
        let account = XCTAttachment(string: "Opened before the index: \(openedBeforeTheIndex). Saw \"not in this vault yet\" before the index arrived: \(sawMissing).")
        account.name = "What the cold launch showed"
        account.lifetime = .keepAlways
        add(account)
        attachScreen(named: "Cold launch by a link, the picture drawn")
    }

    // MARK: A hardware keyboard

    /// Found 2026-12-04 on the review simulator: with a hardware keyboard, Graphite's strip showed at the bottom of the
    /// screen with no software keyboard. With one attached, the note asks for no bar; detached, the strip is back.
    func testWithAHardwareKeyboardTheNoteShowsNoStripOfGraphitesAndWithoutOneItDoes() async throws {
        guard !isPhone else { return }
        // Whether the system sees this machine's keyboard as attached, which the strip followed unfaked on this run.
        let seenBySystem = XCTAttachment(string: "GCKeyboard.coalesced present: \(GCKeyboard.coalesced != nil)")
        seenBySystem.name = "The simulator's keyboard as the system sees it"
        seenBySystem.lifetime = .keepAlways
        add(seenBySystem)
        let vault = try TemporaryVault.make(prefix: "HardwareKeyboardStrip", files: ["Week 1.md": "# Week 1\n\nText of the week.\n"], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Week 1.md"), placement: .currentTab)
        try XCTUnwrap(workspace.markdownSession).viewMode = .livePreview
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.landscape, horizontalSizeClass: .regular)
        var editor: MarkdownTextView?
        try await waitUntil("the note's text view") {
            editor = Self.views(inside: controller.view, matching: MarkdownTextView.self).first { view in view.window != nil && view.bounds.width > 0 }
            return editor != nil
        }
        let textView = try XCTUnwrap(editor)
        textView.isHardwareKeyboardAttached = { true }
        textView.beginEditing()
        try await waitUntil("the note has the keyboard") { textView.isFirstResponder }
        XCTAssertFalse(textView.inputAccessoryView is EditorKeyboardToolbar, "With a hardware keyboard the note asks for no strip.")
        try await waitUntil("no strip of Graphite's in any window") { self.shownStrips().isEmpty }
        attachScreen(named: "Hardware keyboard, no strip")

        textView.isHardwareKeyboardAttached = { false }
        NotificationCenter.default.post(name: .GCKeyboardDidDisconnect, object: nil)
        XCTAssertTrue(textView.inputAccessoryView is EditorKeyboardToolbar, "Detached, the strip is back.")
        try await waitUntil("the strip shown again", timeoutSeconds: 10) { !self.shownStrips().isEmpty }
        attachScreen(named: "Software keyboard, the strip")
        textView.resignFirstResponder()
    }

    // MARK: Helpers

    /// Graphite's strips shown in any window of the scene, the keyboard's own windows included.
    private func shownStrips() -> [EditorKeyboardToolbar] {
        let strips: [EditorKeyboardToolbar] = sceneWindows().flatMap { shown -> [EditorKeyboardToolbar] in
            Self.views(inside: shown, matching: EditorKeyboardToolbar.self)
        }
        return strips.filter { strip in strip.window != nil && !Self.isHidden(strip) && strip.bounds.height > 0 }
    }

    private func sceneWindows() -> [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.flatMap(\.windows)
            .sorted { first, second in first.windowLevel < second.windowLevel }
    }

    /// The screen as the scene's windows draw it, the keyboard's windows over the test's.
    private func attachScreen(named name: String) {
        guard let bounds = window?.bounds else { return }
        let shownWindows = sceneWindows().filter { shown in !shown.isHidden }
        let picture = UIGraphicsImageRenderer(bounds: bounds).image { _ in
            shownWindows.forEach { shown in _ = shown.drawHierarchy(in: shown.frame, afterScreenUpdates: true) }
        }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Whether the view or one of the views holding it is hidden or clear.
    private static func isHidden(_ view: UIView) -> Bool {
        sequence(first: view, next: \.superview).contains { holder in holder.isHidden || holder.alpha == 0 }
    }

    private static func views<View: UIView>(inside parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in ((child as? View).map { [$0] } ?? []) + views(inside: child, matching: type) }
    }

    /// A 4:3 picture with a frame.
    private static func pictureData() throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            UIColor.white.setFill()
            context.fill(CGRect(x: 40, y: 40, width: 320, height: 220))
        }
        return try XCTUnwrap(image.pngData())
    }
}
#endif
