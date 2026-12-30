/**
 * File: CanvasBoardMacInput.swift
 * -------------------------------
 * Layer: UI
 * Description: The canvas board on the Mac with the mouse, the trackpad and the keyboard: a drag pans the board, or in
 *              Write moves, resizes, connects and selects as a finger does on the iPad; a click chooses, and a right click
 *              beside the cards offers the board's commands (`CanvasBoardMenu`); scrolling pans and ⌘-scrolling or a pinch
 *              zooms; Delete, ⌘A, Escape and Edit › Undo act on the board's own history.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a scroll over the board does, from the scroll alone. Pure values.
enum CanvasBoardScroll {
    /// Points a mouse wheel's line of scrolling moves the board, as a list moves a line.
    static let pointsPerLine: CGFloat = 12
    /// How much one point of ⌘-scrolling magnifies the board.
    static let zoomPerPoint: CGFloat = 0.01

    /// How far the board moves for a scroll: with the fingers on a trackpad (natural scrolling gives the fingers' own
    /// direction), a line for each notch of a wheel.
    static func panTranslation(deltaX: CGFloat, deltaY: CGFloat, hasPreciseDeltas: Bool) -> CGSize {
        let factor = hasPreciseDeltas ? 1 : pointsPerLine
        return CGSize(width: deltaX * factor, height: deltaY * factor)
    }

    /// The magnification for a ⌘-scroll: up enlarges, down shrinks.
    static func zoomFactor(deltaY: CGFloat, hasPreciseDeltas: Bool) -> CGFloat {
        exp(deltaY * (hasPreciseDeltas ? 1 : pointsPerLine) * zoomPerPoint)
    }

    /// Whether the board takes a scroll instead of what is under the pointer: a card's note scrolls itself while the
    /// board is read, and a card's text while it is typed; in Write the cards are arranged, not read.
    /// - Parameter isOverCard: Over a card whose content scrolls (`CanvasCardContentScrolling.scrolls`).
    static func boardTakesScroll(isWriting: Bool, isOverCard: Bool, isOverEditedCard: Bool) -> Bool {
        if isOverEditedCard { return false }
        return isWriting || !isOverCard
    }
}

#if os(macOS)
import AppKit

/// On the Mac the board takes the mouse through SwiftUI's gestures and the session's own drag, which decides what a drag
/// grabbed: in Write a card's handle, a connection dot, a card or the empty board, which draws a selection rectangle;
/// while reading, the board itself.
struct CanvasBoardHost: View {
    let session: CanvasSession
    let environment: CanvasCardEnvironment
    @State private var keys = CanvasBoardMacKeys()
    @State private var clicks = CanvasBoardMacClicks()
    @State private var isDragging = false
    @State private var lastMagnification: CGFloat = 1
    /// Goes back to false however the pinch ends, cancelled ones included.
    @GestureState private var isPinching = false
    @State private var pointer = CanvasPointer()

    var body: some View {
        CanvasBoardView(session: session, environment: environment)
            .background { CanvasBoardMacKeyView(session: session, keys: keys) }
            .dragThatAlwaysEnds(minimumDistance: 4, changed: continueDrag, ended: endDrag)
            .onContinuousHover(perform: hover)
            .modifier(CanvasPointerShape(pointer: pointer))
            // Another tab shown in the middle of a drag: the board comes back as it was before it.
            .onDisappear {
                isDragging = false
                session.endDrag(isCancelled: true)
                endPinch()
            }
            .simultaneousGesture(magnifyGesture)
            .onChange(of: isPinching) { _, isPinching in
                if !isPinching { endPinch() }
            }
            // A label named or a card typed in gives the keyboard back to the board, so ⌘Z and Delete act on it again.
            .onChange(of: session.textEdit == nil && session.nameRequest == nil) { _, isNothingTyped in
                guard isNothingTyped, session.isWriting else { return }
                Task { @MainActor in
                    // Once the field has left the window and given up the keyboard.
                    await Task.yield()
                    keys.claimIfNobodyHasIt()
                }
            }
            // One gesture for both: a double-click gesture of its own held every click back for the system's double-click
            // time (half a second) before a card was selected.
            .onTapGesture { location in
                clicks.take(clickNumber: NSApp.currentEvent?.clickCount ?? 1, at: location,
                            modifiers: NSEvent.modifierFlags, in: session, claimKeyboard: claimKeyboardWhileWriting)
            }
    }

    private func continueDrag(_ drag: DragGesture.Value) {
        if !isDragging {
            isDragging = true
            session.beginDrag(atViewPoint: drag.startLocation)
            claimKeyboardWhileWriting()
        }
        session.continueDrag(translation: drag.translation, atViewPoint: drag.location)
        pointer.show(session.draggingCursor)
    }

    /// A board let go with the mouse stops where it is: the trackpad's scrolling coasts by itself. Nil for a drag the
    /// system took away.
    private func endDrag(_ drag: DragGesture.Value?) {
        isDragging = false
        session.endDrag(isCancelled: drag == nil)
        pointer.show(drag.flatMap { drag in session.pointerCursor(atViewPoint: drag.location) })
    }

    private func hover(_ phase: HoverPhase) {
        guard !isDragging else { return }
        switch phase {
        case .active(let location): pointer.show(session.pointerCursor(atViewPoint: location))
        case .ended: pointer.show(nil)
        }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, isPinching, _ in isPinching = true }
            .onChanged { magnify in
                if session.pinchZoom == nil {
                    lastMagnification = 1
                    session.beginPinch()
                }
                session.continuePinch(by: magnify.magnification / lastMagnification, around: magnify.startLocation)
                lastMagnification = magnify.magnification
            }
    }

    private func endPinch() {
        lastMagnification = 1
        session.endPinch()
    }

    private func claimKeyboardWhileWriting() {
        guard session.isWriting, session.textEdit == nil else { return }
        keys.claim()
    }
}

/// The board's clicks. A click acts as it is made, and a second one soon after it, a double click, acts on top of it, as a
/// first click selects a file in Finder and the second opens it.
@MainActor
final class CanvasBoardMacClicks {
    private var heldClick: Task<Void, Never>?

    /// - Parameter clickNumber: 1 for a click, 2 for the second of a double click, as AppKit counts them.
    func take(clickNumber: Int, at location: CGPoint, modifiers: NSEvent.ModifierFlags, in session: CanvasSession, claimKeyboard: @escaping () -> Void) {
        heldClick?.cancel()
        heldClick = nil
        guard clickNumber == 1 else {
            if clickNumber == 2 { session.doubleTap(atViewPoint: location) }
            return
        }
        // Reading, a click is the card's own (a link, a checkbox); the board has nothing to choose.
        guard session.isWriting else { return }
        let extendsSelection = modifiers.contains(.shift) || modifiers.contains(.command)
        guard session.tapZoomsPicture(atViewPoint: location, extendsSelection: extendsSelection) else {
            session.tap(atViewPoint: location, extendsSelection: extendsSelection)
            return claimKeyboard()
        }
        // The one click with something else to wait for: on the selected picture it opens the picture over the window, where
        // a double click zooms the board to its card.
        heldClick = Task {
            do { try await session.clock.sleep(for: .seconds(NSEvent.doubleClickInterval)) } catch { return } // A second click came.
            session.tap(atViewPoint: location, extendsSelection: extendsSelection)
            claimKeyboard()
        }
    }
}

/// The board's key view, reached by the host to take the keyboard after a click.
@MainActor
final class CanvasBoardMacKeys {
    weak var view: CanvasBoardMacKeyNSView?

    func claim() {
        guard let view, let window = view.window, window.firstResponder !== view, view.acceptsFirstResponder else { return }
        window.makeFirstResponder(view)
    }

    /// Takes the keyboard when the window holds it itself, as it does once a field on the board has closed: a field
    /// elsewhere that took it (the search, the sidebar) keeps it.
    func claimIfNobodyHasIt() {
        guard let window = view?.window, window.firstResponder == nil || window.firstResponder === window else { return }
        claim()
    }
}

/// An invisible view behind the board that holds the keyboard while the board is arranged, and takes scrolling over it.
private struct CanvasBoardMacKeyView: NSViewRepresentable {
    let session: CanvasSession
    let keys: CanvasBoardMacKeys

    func makeNSView(context: Context) -> CanvasBoardMacKeyNSView {
        let view = CanvasBoardMacKeyNSView()
        view.session = session
        keys.view = view
        return view
    }

    func updateNSView(_ view: CanvasBoardMacKeyNSView, context: Context) {
        view.session = session
        keys.view = view
        // Leaving Write gives the keyboard back to the window, as Delete and ⌘A no longer act on the board.
        if !session.isWriting, view.window?.firstResponder === view { view.window?.makeFirstResponder(nil) }
    }

    static func dismantleNSView(_ view: CanvasBoardMacKeyNSView, coordinator: ()) {
        view.stopWatchingEvents()
    }
}

/// Answers the keys and Edit menu items of an arranged board, and pans or zooms the board for a scroll over it. It sits
/// behind the board and takes no clicks.
final class CanvasBoardMacKeyNSView: NSView, NSUserInterfaceValidations {
    weak var session: CanvasSession?
    private var scrollMonitor: Any?
    private var menuMonitor: Any?
    private var scrollGesture = MacScrollGesture()
    /// When the last scroll arrived, to tell a momentum's speed.
    private var lastScrollSeconds: TimeInterval = 0

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { session?.isWriting ?? false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var undoManager: UndoManager? { session?.undoManager ?? super.undoManager }

    // MARK: Keys and the Edit menu

    override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }

    override func deleteBackward(_ sender: Any?) { session?.deleteSelection() }
    override func deleteForward(_ sender: Any?) { session?.deleteSelection() }
    @objc func delete(_ sender: Any?) { session?.deleteSelection() }
    override func cancelOperation(_ sender: Any?) { session?.clearSelection() }
    override func selectAll(_ sender: Any?) { session?.selectAll() }

    /// The window answers Undo and Redo with its own history, which never holds the board's steps.
    @objc func undo(_ sender: Any?) {
        guard let history = session?.undoManager, history.canUndo else { return }
        history.undo()
    }

    @objc func redo(_ sender: Any?) {
        guard let history = session?.undoManager, history.canRedo else { return }
        history.redo()
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): session?.undoManager.canUndo ?? false
        case #selector(redo(_:)): session?.undoManager.canRedo ?? false
        case #selector(delete(_:)): session?.hasSelection ?? false
        case #selector(selectAll(_:)): session?.isWriting ?? false
        default: true
        }
    }

    // MARK: Scrolling

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopWatchingEvents()
        guard window != nil else { return }
        // The cards above this view take the scrolls they are under, so the board watches the window's scrolls itself.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.takeScroll(event) else { return event }
            return nil
        }
        // Nor does this view get the clicks: it is behind the board. A card answers its own (`CanvasCardMenuItems`).
        menuMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, let menu = self.menuBesideCards(for: event) else { return event }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return nil
        }
    }

    /// The board's menu for a right click, or a click with ⌃ held, on a group, a connection or the empty board; nil for any
    /// other click, and for one on a card or on something over the board, as the field a label is typed in.
    func menuBesideCards(for event: NSEvent) -> NSMenu? {
        guard event.type == .rightMouseDown || event.modifierFlags.contains(.control), event.window === window, window?.attachedSheet == nil,
              !OverlayScrollAreaView.covers(event.locationInWindow, of: window) else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        guard let session, session.nameRequest == nil, bounds.contains(point), !isHiddenOrHasHiddenAncestor else { return nil }
        return CanvasBoardMenu.menu(at: point, in: session)
    }

    func stopWatchingEvents() {
        for monitor in [scrollMonitor, menuMonitor].compactMap({ monitor in monitor }) { NSEvent.removeMonitor(monitor) }
        scrollMonitor = nil
        menuMonitor = nil
    }

    /// Takes a scroll of the window for the board, with its momentum (`MacScrollGesture`); false leaves it to what is under
    /// the pointer, as a palette over the board.
    func takeScroll(_ event: NSEvent) -> Bool {
        let isTaken = scrollGesture.takes(event) {
            event.window === window && !OverlayScrollAreaView.covers(event.locationInWindow, of: window)
                && boardTakesScroll(at: convert(event.locationInWindow, from: nil))
        }
        guard isTaken, let session, !isHiddenOrHasHiddenAncestor else { return false }
        let deltaX = event.scrollingDeltaX, deltaY = event.scrollingDeltaY, hasPreciseDeltas = event.hasPreciseScrollingDeltas
        let seconds = event.timestamp - lastScrollSeconds
        lastScrollSeconds = event.timestamp
        if hasPreciseDeltas, !scrollGesture.holdsCommand, let step = TrackpadScrollStep(phase: event.phase, momentumPhase: event.momentumPhase) {
            session.scrollByTrackpad(by: CanvasBoardScroll.panTranslation(deltaX: deltaX, deltaY: deltaY, hasPreciseDeltas: true),
                                     step: step, seconds: seconds)
            return true
        }
        // Fingers put on the trackpad or lifted from it are told as scrolls of nothing.
        guard deltaX != 0 || deltaY != 0 else { return true }
        session.stopViewportAnimation()
        session.stopPanGlide()
        var viewport = session.viewport
        if scrollGesture.holdsCommand {
            viewport.zoom(by: CanvasBoardScroll.zoomFactor(deltaY: deltaY, hasPreciseDeltas: hasPreciseDeltas),
                          around: convert(scrollGesture.locationInWindow, from: nil))
        } else {
            viewport.pan(byViewTranslation: CanvasBoardScroll.panTranslation(deltaX: deltaX, deltaY: deltaY, hasPreciseDeltas: hasPreciseDeltas))
        }
        session.viewport = viewport
        return true
    }

    /// Whether a scroll that begins at `point` in this view is the board's, not a card's.
    private func boardTakesScroll(at point: CGPoint) -> Bool {
        guard let session, bounds.contains(point), !isHiddenOrHasHiddenAncestor else { return false }
        var isOverCard = false, isOverEditedCard = false
        if case .node(let identifier)? = session.target(atViewPoint: point, includesEdges: false) {
            isOverCard = session.file.nodes.first { node in node.id == identifier }.map(CanvasCardContentScrolling.scrolls) ?? false
            isOverEditedCard = session.textEdit?.nodeIdentifier == identifier
        }
        return CanvasBoardScroll.boardTakesScroll(isWriting: session.isWriting, isOverCard: isOverCard, isOverEditedCard: isOverEditedCard)
    }
}
#endif
