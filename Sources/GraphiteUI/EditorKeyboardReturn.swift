/**
 * File: EditorKeyboardReturn.swift
 * --------------------------------
 * Layer: UI
 * Description: Gives the keyboard back to the note after a palette, a field, a sheet or the tab overview took it and went.
 *              A note takes the keyboard only after a touch in it or when asked (`MarkdownTextView`), so UIKit cannot
 *              restore it by itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// Decides, from what is seen in the window, whether the note that lost the keyboard gets it back.
struct EditorKeyboardReturnDecision: Equatable {
    /// What is in the way of the note's keyboard now.
    struct Sighting: Equatable {
        /// A sheet, an alert, a popover or the tab overview is over the note.
        var isCovered = false
        /// A field outside the note has the keyboard.
        var isFieldEditing = false
        /// The field that took the keyboard is still in the window, whether or not it has it.
        var isFieldShown = false
    }

    enum Outcome: Equatable { case wait, giveBack, forget }

    /// How long a field that let the keyboard go may stay in the window, as a palette fading out does. One that stays
    /// longer, as the sidebar's filter, was left by the person, who put the keyboard away.
    static let longestFade = Duration.seconds(1)

    private var letGoAt: Duration?

    /// Takes in a sighting made at `time`.
    mutating func outcome(of sighting: Sighting, at time: Duration) -> Outcome {
        if sighting.isCovered || sighting.isFieldEditing {
            letGoAt = nil
            return .wait
        }
        guard sighting.isFieldShown else { return .giveBack }
        guard let letGoAt else {
            letGoAt = time
            return .wait
        }
        return time - letGoAt >= Self.longestFade ? .forget : .wait
    }
}

extension View {
    /// Marks a view laid over the note, such as the tab overview, that takes the keyboard from it and gives it back as it
    /// goes. A sheet or a field needs no mark.
    @ViewBuilder func borrowsEditorKeyboard() -> some View {
        #if canImport(UIKit)
        background { EditorKeyboardBorrower().frame(width: 0, height: 0).accessibilityHidden(true) }
        #else
        self
        #endif
    }
}

#if canImport(UIKit)
import UIKit

/// The mark of a view that borrows the note's keyboard while it is in the window.
private struct EditorKeyboardBorrower: UIViewRepresentable {
    func makeUIView(context: Context) -> EditorKeyboardBorrowerView { EditorKeyboardBorrowerView() }
    func updateUIView(_ view: EditorKeyboardBorrowerView, context: Context) {}
}

final class EditorKeyboardBorrowerView: UIView {
    private static let shownViews = NSHashTable<EditorKeyboardBorrowerView>.weakObjects()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { Self.shownViews.remove(self) } else { Self.shownViews.add(self) }
    }

    static func isShown(in window: UIWindow) -> Bool {
        shownViews.allObjects.contains { view in view.window === window }
    }
}

/// Watches what took the keyboard from one note's text view, only while something has it, and gives it back.
@MainActor
final class EditorKeyboardReturn {
    private weak var textView: MarkdownTextView?
    private weak var field: UIView?
    private var decision = EditorKeyboardReturnDecision()
    private var runLoopObserver: CFRunLoopObserver?
    private var lastLook: Task<Void, Never>?
    private let clock: any ApplicationClock

    init(clock: any ApplicationClock = LiveApplicationClock()) {
        self.clock = clock
    }

    isolated deinit { forget() }

    /// Whether the keyboard comes back to the note once what took it goes.
    var isWaiting: Bool { runLoopObserver != nil }

    /// The note's text view lost the keyboard. What took it is looked for on the next turn: a field becomes first
    /// responder, and a sheet is presented, after the text view has let go.
    func editingEnded(in textView: MarkdownTextView) {
        guard !textView.refusesFocus, textView.isEditable else { return }
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, let window = textView.window, !textView.isFirstResponder else { return }
            field = fieldEditing(in: window, outside: textView)
            guard field != nil || isCovered(textView) else { return } // The person put the keyboard away.
            self.textView = textView
            decision = EditorKeyboardReturnDecision()
            startWatching()
        }
    }

    /// Something else happened to the note or its keyboard: it is not given back.
    func forget() {
        if let runLoopObserver { CFRunLoopObserverInvalidate(runLoopObserver) }
        runLoopObserver = nil
        lastLook?.cancel()
        lastLook = nil
        field = nil
    }

    private func startWatching() {
        guard runLoopObserver == nil else { return }
        // As `PresentedScreenObserver`: whatever dismisses a palette or a sheet wakes the run loop.
        let beforeWaiting = CFRunLoopActivity.beforeWaiting.rawValue
        guard let observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, beforeWaiting, true, CFIndex.max, { [weak self] _, _ in
            // The observer is on the main run loop, so it is called on the main thread.
            MainActor.assumeIsolated { self?.look() }
        }) else { return }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        runLoopObserver = observer
    }

    private func look() {
        guard let textView, let window = textView.window else { return forget() }
        guard !textView.isFirstResponder else { return forget() }
        var sighting = EditorKeyboardReturnDecision.Sighting(isCovered: isCovered(textView))
        if !sighting.isCovered {
            if field?.isFirstResponder == true {
                sighting.isFieldEditing = true
            } else if let nextField = fieldEditing(in: window, outside: textView) {
                field = nextField
                sighting.isFieldEditing = true
            }
        }
        sighting.isFieldShown = field?.window != nil
        switch decision.outcome(of: sighting, at: clock.now) {
        case .wait:
            if !sighting.isCovered, !sighting.isFieldEditing { lookAgainAfterTheFade() }
        case .forget:
            forget()
        case .giveBack:
            forget()
            // The run loop is about to sleep; the keyboard comes on its next turn.
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, let window = textView.window, !isCovered(textView),
                      Self.isKeyboardFree(in: window) else { return }
                textView.beginEditing()
            }
        }
    }

    /// A field left in the window by a person who put the keyboard away wakes nothing: the last look is timed.
    private func lookAgainAfterTheFade() {
        guard lastLook == nil else { return }
        lastLook = Task { [weak self, clock] in
            do { try await clock.sleep(for: EditorKeyboardReturnDecision.longestFade) } catch { return } // Forgotten meanwhile.
            self?.lastLook = nil
            if self?.isWaiting == true { self?.look() }
        }
    }

    /// Nothing the person went on to, such as a PDF or a canvas, has the keyboard; the file list's Undo only waits for ⌘Z.
    private static func isKeyboardFree(in window: UIWindow) -> Bool {
        guard let responder = FileUndoKeyResponder.firstResponder(in: window) else { return true }
        return responder is HistoryResponderView
    }

    private func isCovered(_ textView: MarkdownTextView) -> Bool {
        textView.isCoveredByPresentedScreen || textView.window.map(EditorKeyboardBorrowerView.isShown(in:)) ?? false
    }

    /// The field with the keyboard, when it is not the note's own (a table's cell) nor another note.
    private func fieldEditing(in window: UIWindow, outside textView: MarkdownTextView) -> UIView? {
        guard let responder = FileUndoKeyResponder.firstResponder(in: window), responder is any UITextInput, !(responder is MarkdownTextView),
              !responder.isDescendant(of: textView) else { return nil }
        return responder
    }
}
#endif
