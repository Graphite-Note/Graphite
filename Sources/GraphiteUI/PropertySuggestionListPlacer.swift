/**
 * File: PropertySuggestionListPlacer.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Measures the room below a property's field for the list under it, above the keyboard, and moves the note
 *              once so that the field and its list are both in sight.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI

/// The field above the list, which stays in sight with it: a row's 44 points and the room around it.
private let heightOfFieldAboveList: CGFloat = 56

#if canImport(UIKit)
/// Stands behind the list, as large as it, in whatever scroll view holds the panel.
struct PropertySuggestionListPlacer: UIViewRepresentable {
    let listHeight: CGFloat
    let roomDidChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> PropertySuggestionListPlacerView { PropertySuggestionListPlacerView() }

    func updateUIView(_ view: PropertySuggestionListPlacerView, context: Context) {
        view.roomDidChange = roomDidChange
        view.listHeight = listHeight
    }
}

final class PropertySuggestionListPlacerView: UIView {
    var roomDidChange: ((CGFloat) -> Void)?
    var listHeight: CGFloat = 0 {
        didSet { if listHeight > oldValue { showFieldAndList() } }
    }
    private var measuredRoom: CGFloat?
    /// How long the list waits for the keyboard: with a hardware keyboard, none may come.
    private static let longestWaitForKeyboard = TimeInterval(0.35)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidChange), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else { return }
        if keyboardTop(in: window) < window.bounds.maxY - window.safeAreaInsets.bottom - 1 { return measureRoom() }
        // The list opens once the keyboard has said how high it is, so it is laid out once at its height.
        perform(#selector(measureRoomIfUnmeasured), with: nil, afterDelay: Self.longestWaitForKeyboard)
    }

    /// On the next turn, when the keyboard's layout guide has its new frame.
    @objc private func keyboardWillShow() { DispatchQueue.main.async { [weak self] in self?.measureRoom() } }

    @objc private func keyboardDidChange() { if measuredRoom != nil { measureRoom() } }

    @objc private func measureRoomIfUnmeasured() { if measuredRoom == nil { measureRoom() } }

    private func measureRoom() {
        guard let window, let visibleRange = visibleRange(in: window) else { return }
        let room = max(0, visibleRange.upperBound - visibleRange.lowerBound - heightOfFieldAboveList - KeyboardRoom.margin)
        guard room != measuredRoom else { return }
        measuredRoom = room
        roomDidChange?(room)
    }

    /// Where the keyboard begins, or the bottom of the window's safe area without one. The guide is the root view's: a
    /// window's own never gets a frame (seen in a small program on iOS 27).
    private func keyboardTop(in window: UIWindow) -> CGFloat {
        let bottomOfSafeArea = window.bounds.maxY - window.safeAreaInsets.bottom
        guard let rootView = window.rootViewController?.view else { return bottomOfSafeArea }
        let keyboardFrame = rootView.keyboardLayoutGuide.layoutFrame
        // Asked for the first time, the guide has its frame with the next layout.
        guard !keyboardFrame.isEmpty else { rootView.setNeedsLayout(); return bottomOfSafeArea }
        return min(bottomOfSafeArea, rootView.convert(keyboardFrame, to: window).minY)
    }

    /// The part of the panel's scroll view that is seen, from top to bottom in the window: clear of the bars over it and of
    /// the keyboard.
    private func visibleRange(in window: UIWindow) -> ClosedRange<CGFloat>? {
        let shownFrame = enclosingScrollView.map { scrollView in
            scrollView.convert(scrollView.bounds.inset(by: scrollView.adjustedContentInset), to: window)
        } ?? window.bounds.inset(by: window.safeAreaInsets)
        let bottom = min(shownFrame.maxY, keyboardTop(in: window))
        return bottom > shownFrame.minY ? shownFrame.minY...bottom : nil
    }

    /// Moves the note as far as the field and the list need, once the note has made room for the list. A note the person
    /// scrolls afterwards stays where they leave it.
    private func showFieldAndList() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, let scrollView = enclosingScrollView, let visibleRange = visibleRange(in: window) else { return }
            window.layoutIfNeeded()
            let place = convert(bounds, to: scrollView)
            let fieldAndList = CGRect(x: place.minX, y: place.minY - heightOfFieldAboveList, width: place.width,
                                      height: listHeight + heightOfFieldAboveList)
            let shownFrame = scrollView.convert(scrollView.bounds, to: window)
            guard let offset = KeyboardRoom.offset(showing: fieldAndList, currentOffset: scrollView.contentOffset.y, viewHeight: scrollView.bounds.height,
                                                   coveredTop: visibleRange.lowerBound - shownFrame.minY,
                                                   coveredBottom: shownFrame.maxY - visibleRange.upperBound) else { return }
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: !GraphiteMotion.isReduced)
        }
    }
}
#else
/// Stands behind the list, as large as it, in whatever scroll view holds the panel.
struct PropertySuggestionListPlacer: NSViewRepresentable {
    let listHeight: CGFloat
    let roomDidChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> PropertySuggestionListPlacerView { PropertySuggestionListPlacerView() }

    func updateNSView(_ view: PropertySuggestionListPlacerView, context: Context) {
        view.roomDidChange = roomDidChange
        view.listHeight = listHeight
    }
}

final class PropertySuggestionListPlacerView: NSView {
    var roomDidChange: ((CGFloat) -> Void)?
    var listHeight: CGFloat = 0 {
        didSet { if listHeight > oldValue { showFieldAndList() } }
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        let shownHeight = enclosingScrollView.map { scrollView in
            scrollView.contentView.bounds.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom
        } ?? window.contentLayoutRect.height
        let room = max(0, shownHeight - heightOfFieldAboveList - KeyboardRoom.margin)
        // Not during the view's own update, which SwiftUI answers with a warning.
        DispatchQueue.main.async { [weak self] in self?.roomDidChange?(room) }
    }

    /// Moves the note as far as the field and the list need, once the note has made room for the list.
    private func showFieldAndList() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let scrollView = enclosingScrollView, let documentView = scrollView.documentView, documentView.isFlipped else { return }
            window?.layoutIfNeeded()
            let clipView = scrollView.contentView
            let place = convert(bounds, to: documentView)
            let fieldAndList = CGRect(x: place.minX, y: place.minY - heightOfFieldAboveList, width: place.width,
                                      height: listHeight + heightOfFieldAboveList)
            guard let offset = KeyboardRoom.offset(showing: fieldAndList, currentOffset: clipView.bounds.minY, viewHeight: clipView.bounds.height,
                                                   coveredTop: scrollView.contentInsets.top, coveredBottom: scrollView.contentInsets.bottom)
            else { return }
            clipView.scroll(to: clipView.constrainBoundsRect(CGRect(origin: CGPoint(x: clipView.bounds.minX, y: offset), size: clipView.bounds.size)).origin)
            scrollView.reflectScrolledClipView(clipView)
        }
    }
}
#endif
