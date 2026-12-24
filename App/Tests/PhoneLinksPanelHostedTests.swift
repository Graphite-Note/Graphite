/**
 * File: PhoneLinksPanelHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Links and Outline on an iPhone: beside the note in iPhone Duo's open display, over it as a sheet in a
 *              phone's width, and never in the system's inspector, which froze the turned device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The panel around a stand-in for the note, a plain view whose identity shows whether SwiftUI made it again. The window's
/// width class stands in for opening and closing the device. Nothing plays sound.
@MainActor
final class PhoneLinksPanelHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.rootViewController?.dismiss(animated: false)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    @Observable final class Presentation { var isPresented = false }

    private final class NoteView: UIView {}
    private final class PanelView: UIView {}
    private struct Hosted<Hosting: UIView>: UIViewRepresentable {
        let make: @MainActor () -> Hosting
        func makeUIView(context: Context) -> Hosting { make() }
        func updateUIView(_ view: Hosting, context: Context) {}
    }
    private struct Screen: View {
        @Bindable var presentation: Presentation
        var body: some View {
            Hosted { NoteView() }.modifier(PhoneLinksPanel(isPresented: $presentation.isPresented) { Hosted { PanelView() } })
        }
    }

    private func show(_ presentation: Presentation) throws -> UIHostingController<Screen> {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: Screen(presentation: presentation))
        controller.traitOverrides.horizontalSizeClass = .regular
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return controller
    }

    private func first<Wanted: UIView>(_ kind: Wanted.Type, in view: UIView) -> Wanted? {
        (view as? Wanted) ?? view.subviews.lazy.compactMap { child in self.first(kind, in: child) }.first
    }

    func testThePanelStandsBesideTheNoteAndTheNoteStaysTheSameView() async throws {
        let presentation = Presentation()
        let controller = try show(presentation)
        try await waitUntil("the note shows", timeoutSeconds: 10) { self.first(NoteView.self, in: controller.view) != nil }
        let note = try XCTUnwrap(first(NoteView.self, in: controller.view))
        let width = controller.view.bounds.width

        presentation.isPresented = true
        try await waitUntil("the panel shows beside the note", timeoutSeconds: 10) { self.first(PanelView.self, in: controller.view) != nil }
        controller.view.layoutIfNeeded()
        XCTAssertNil(controller.presentedViewController, "No sheet in a regular width.")
        XCTAssertTrue(first(NoteView.self, in: controller.view) === note)
        XCTAssertLessThan(note.bounds.width, width, "The note makes room.")

        presentation.isPresented = false
        try await waitUntil("the panel leaves", timeoutSeconds: 10) { self.first(PanelView.self, in: controller.view) == nil }
        XCTAssertTrue(first(NoteView.self, in: controller.view) === note)
    }

    /// Closing the device turns the panel into the sheet; opening it again brings the panel back. Neither forgets that
    /// it was open.
    func testClosingTheDeviceMakesItASheetAndOpeningItAPanelAgain() async throws {
        let presentation = Presentation()
        let controller = try show(presentation)
        presentation.isPresented = true
        try await waitUntil("the panel shows beside the note", timeoutSeconds: 10) { self.first(PanelView.self, in: controller.view) != nil }
        let note = try XCTUnwrap(first(NoteView.self, in: controller.view))

        controller.traitOverrides.horizontalSizeClass = .compact
        try await waitUntil("closed: the sheet shows", timeoutSeconds: 10) { controller.presentedViewController != nil }
        XCTAssertTrue(presentation.isPresented)

        controller.traitOverrides.horizontalSizeClass = .regular
        try await waitUntil("opened: the panel stands beside the note", timeoutSeconds: 10) {
            controller.presentedViewController == nil && self.first(PanelView.self, in: controller.view) != nil
        }
        // SwiftUI reports the sheet's end about half a second after the change of width; that report closed the panel.
        try await expectThroughout(seconds: 1.5, "the panel stays once the sheet is gone") {
            self.first(PanelView.self, in: controller.view) != nil
        }
        XCTAssertTrue(presentation.isPresented)
        XCTAssertTrue(first(NoteView.self, in: controller.view) === note)
    }
}
#endif
