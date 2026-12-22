/**
 * File: PhotoPickerWhenAskedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A photo picker behind a button or a note is made when it is first asked for, opens then, and opens again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PhotoPickerWhenAskedTests: XCTestCase {
    @Observable final class PickerState {
        var isAsked = false
        @ObservationIgnored var makingCount = 0
    }

    /// A page with a picker behind it; a sheet stands in for the system's photo picker, which SwiftUI presents as one.
    private struct Page: View {
        @Bindable var state: PickerState

        var body: some View {
            Text("Page").frame(width: 400, height: 300)
                .photoPickerWhenAsked(state.isAsked) { place in
                    let _ = state.makingCount += 1
                    place.sheet(isPresented: $state.isAsked) { Text("Picker").frame(width: 200, height: 100) }
                }
        }
    }

    func testThePickerIsMadeWhenAskedForAndOpensEachTime() async throws {
        let state = PickerState()
        let window = NSWindow(contentViewController: NSHostingController(rootView: Page(state: state)))
        window.isReleasedWhenClosed = false
        // Its sheets are windows of their own, so the page is away from the screen as well.
        window.setFrameOrigin(NSPoint(x: -6_000, y: -6_000))
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.close() }
        window.layoutIfNeeded()
        window.displayIfNeeded()
        XCTAssertEqual(state.makingCount, 0, "Opening the page makes no picker, so nothing waits for the Photos service.")

        for time in ["first", "second"] {
            state.isAsked = true
            try await waitUntil("the picker opens the \(time) time") { window.sheets.count == 1 }
            state.isAsked = false
            try await waitUntil("the picker closes the \(time) time") { window.sheets.isEmpty }
        }
        XCTAssertGreaterThan(state.makingCount, 0)
    }
}
#endif
