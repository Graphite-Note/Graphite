/**
 * File: PhotoPickerWhenAskedHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The system's photo picker, made only when it is asked for, opens over the page in the hosted app, closes,
 *              and opens again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(iOS)
import PhotosUI
import SwiftUI
import UIKit
import XCTest
@testable import GraphiteUI

@MainActor
final class PhotoPickerWhenAskedHostedTests: XCTestCase {
    @Observable final class PickerState {
        var isAsked = false
        var pickedPhoto: PhotosPickerItem?
    }

    private struct Page: View {
        @Bindable var state: PickerState

        var body: some View {
            Text("Page")
                .photoPickerWhenAsked(state.isAsked) { place in
                    place.photosPicker(isPresented: $state.isAsked, selection: $state.pickedPhoto, matching: .images)
                }
        }
    }

    func testThePhotoPickerOpensEachTimeItIsAskedFor() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let state = PickerState()
        let page = UIHostingController(rootView: Page(state: state))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }

        for time in ["first", "second"] {
            state.isAsked = true
            try await waitUntil("the picker opens the \(time) time") { page.presentedViewController?.viewIfLoaded?.window != nil }
            state.isAsked = false
            try await waitUntil("the picker closes the \(time) time") { page.presentedViewController == nil }
        }
    }
}
#endif
