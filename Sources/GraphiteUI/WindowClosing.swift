/**
 * File: WindowClosing.swift
 * -------------------------
 * Layer: UI
 * Description: Close Window on the iPad: what the menu bar, the More menu and the command palette call, who offers it,
 *              and the window scene it closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI

/// Closes the window that offers it: present only on the iPad while the app has another window (`WindowSessions`), so
/// the menu bar, the More menu and the command palette show Close Window exactly when it can close one. The Mac's File
/// menu closes its windows through AppKit. It always closes the same window, so any two values are equal and views that
/// read it do not update needlessly.
struct WindowClosing: Equatable {
    let closeWindow: () -> Void
    static func == (leftClosing: WindowClosing, rightClosing: WindowClosing) -> Bool { true }
}

extension EnvironmentValues {
    /// The window's Close Window, for its More menus; nil where it is not offered.
    @Entry var windowClosing: WindowClosing? = nil
}

/// Offers Close Window to the window's views (`EnvironmentValues.windowClosing`): on the iPad while the app has another
/// window, nowhere on the Mac. `save` saves what the window holds and answers whether it could; the window's root view
/// passes it on to the menu bar and the command palette (`WindowActions`).
struct WindowClosingOffer: ViewModifier {
    let processServices: ProcessServices
    let save: @MainActor () async -> Bool
    #if canImport(UIKit)
    @State private var windowScene = WindowSceneHolder()
    #endif

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content
            .background { WindowSceneReader(holder: windowScene) }
            .environment(\.windowClosing, WindowClosing.offered(by: processServices.windowSessions, save: save, windowScene: windowScene))
        #else
        content
        #endif
    }
}

#if canImport(UIKit)
import UIKit

extension WindowClosing {
    /// Saves what the window holds, as leaving the screen does, then closes its scene. A save that fails keeps the window
    /// open with the error shown, so nothing unsaved goes with it.
    @MainActor
    static func offered(by windowSessions: WindowSessions, save: @escaping @MainActor () async -> Bool,
                        windowScene: WindowSceneHolder) -> WindowClosing? {
        guard windowSessions.offersClosing else { return nil }
        return WindowClosing { [weak windowScene] in
            Task { @MainActor in
                guard await save(), let scene = windowScene?.windowScene else { return }
                windowSessions.close(scene)
            }
        }
    }
}

/// The scene of the window a view is in, kept weakly once the view is in a window (`WindowSceneReader`).
@MainActor
final class WindowSceneHolder {
    fileprivate(set) weak var windowScene: UIWindowScene?
}

/// An empty view that hands the scene of its window to `holder`, as it joins a window.
struct WindowSceneReader: UIViewRepresentable {
    let holder: WindowSceneHolder

    func makeUIView(context: Context) -> WindowSceneReaderView { WindowSceneReaderView(holder: holder) }

    func updateUIView(_ view: WindowSceneReaderView, context: Context) {}
}

final class WindowSceneReaderView: UIView {
    private let holder: WindowSceneHolder

    init(holder: WindowSceneHolder) {
        self.holder = holder
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let windowScene = window?.windowScene { holder.windowScene = windowScene }
    }
}
#endif
