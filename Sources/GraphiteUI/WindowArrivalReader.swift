/**
 * File: WindowArrivalReader.swift
 * -------------------------------
 * Layer: UI
 * Description: Says when the view it lies behind is put in a window. `onAppear` says it for a sheet as well that UIKit
 *              refused to present because something else was open.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI

#if os(macOS)
struct WindowArrivalReader: NSViewRepresentable {
    let didArrive: @MainActor () -> Void

    func makeNSView(context: Context) -> WindowArrivalView { WindowArrivalView(didArrive: didArrive) }

    func updateNSView(_ view: WindowArrivalView, context: Context) {}
}

final class WindowArrivalView: NSView {
    private var didArrive: (@MainActor () -> Void)?

    init(didArrive: @escaping @MainActor () -> Void) {
        self.didArrive = didArrive
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, let didArrive else { return }
        self.didArrive = nil
        // Not while SwiftUI puts its views in place: the state this changes belongs to a view being updated.
        Task { @MainActor in didArrive() }
    }
}
#else
struct WindowArrivalReader: UIViewRepresentable {
    let didArrive: @MainActor () -> Void

    func makeUIView(context: Context) -> WindowArrivalView { WindowArrivalView(didArrive: didArrive) }

    func updateUIView(_ view: WindowArrivalView, context: Context) {}
}

final class WindowArrivalView: UIView {
    private var didArrive: (@MainActor () -> Void)?

    init(didArrive: @escaping @MainActor () -> Void) {
        self.didArrive = didArrive
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let didArrive else { return }
        self.didArrive = nil
        // Not while SwiftUI puts its views in place: the state this changes belongs to a view being updated.
        Task { @MainActor in didArrive() }
    }
}
#endif
