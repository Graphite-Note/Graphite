/**
 * File: PaletteKeyboardReturn.swift
 * ---------------------------------
 * Layer: UI
 * Description: Gives the Mac's keyboard back to what had it before a palette opened.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

#if os(macOS)
import SwiftUI

/// An empty view behind a palette. As it enters the window it remembers what has the keyboard (a note, the file tree), and
/// once it has left it gives the keyboard back, unless what the palette opened took it: a palette closed with Escape left
/// the keyboard with nobody, and the note had to be clicked to type on. The tab overview and the zoomed picture have it too:
/// the note of a tab chosen under any of them (⌃Tab, ⌘1, ⌘W) gets the keyboard only once it has gone.
struct PaletteKeyboardReturn: NSViewRepresentable {
    /// True for a cover that has the keyboard itself rather than a text field in it (the zoomed picture).
    var hasKeyboardWithoutField = false
    /// False once what lies over the note is only fading away.
    var isCovering: () -> Bool = { true }

    func makeNSView(context: Context) -> PaletteKeyboardReturnView {
        let view = PaletteKeyboardReturnView()
        view.hasKeyboardWithoutField = hasKeyboardWithoutField
        view.isCovering = isCovering
        return view
    }

    func updateNSView(_ view: PaletteKeyboardReturnView, context: Context) { view.isCovering = isCovering }
}

final class PaletteKeyboardReturnView: NSView {
    private static let shownViews = NSHashTable<PaletteKeyboardReturnView>.weakObjects()
    var hasKeyboardWithoutField = false
    var isCovering: () -> Bool = { true }
    private weak var previousHolder: NSView?
    /// What this one opened over, as the quick switcher over the tab overview.
    private weak var coverUnderIt: PaletteKeyboardReturnView?

    /// Whether a palette lies over `view`, which then gets the keyboard once the palette has gone and must not take it now:
    /// what is typed on would go into a note nobody sees. With a palette over the tab overview, once both have gone.
    static func keepsKeyboard(from view: NSView) -> Bool {
        guard let window = view.window, var cover = covers(of: window).first else { return false }
        while let lowerCover = cover.coverUnderIt, lowerCover.window === window, lowerCover.isCovering() { cover = lowerCover }
        cover.previousHolder = view
        // One that is only fading away has nothing more to give.
        cover.coverUnderIt = nil
        return true
    }

    /// The note's text that has the keyboard, itself or by a field in it.
    static func noteText(with holder: NSResponder?) -> MarkdownMacTextView? {
        var view = holder as? NSView
        while let candidate = view {
            if let noteText = candidate as? MarkdownMacTextView { return noteText }
            view = candidate.superview
        }
        return nil
    }

    /// The palette's command went to a side without a note's text: once the palette has gone, the note it opened over,
    /// on the side left, does not get the keyboard back.
    static func forgetNotesWithKeyboard(where isOpenHere: (MarkdownMacTextView) -> Bool) {
        for cover in shownViews.allObjects where noteText(with: cover.previousHolder).map(isOpenHere) == true { cover.previousHolder = nil }
    }

    /// The text field being typed in, if one has the window's keyboard.
    static func fieldWithKeyboard(in window: NSWindow) -> NSView? {
        (window.firstResponder as? NSTextView)?.isFieldEditor == true ? keyboardHolder(in: window) : nil
    }

    private static func covers(of window: NSWindow) -> [PaletteKeyboardReturnView] {
        shownViews.allObjects.filter { shownView in shownView.window === window && shownView.isCovering() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return Self.shownViews.remove(self) }
        let covers = Self.covers(of: window).filter { cover in cover !== self }
        coverUnderIt = covers.first { cover in !covers.contains { otherCover in otherCover.coverUnderIt === cover } }
        Self.shownViews.add(self)
        previousHolder = Self.keyboardHolder(in: window)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard newWindow == nil, let window, let previousHolder else { return }
        // What opened over this one gives the keyboard back in its place.
        for cover in Self.shownViews.allObjects where cover.coverUnderIt === self {
            cover.previousHolder = previousHolder
            cover.coverUnderIt = coverUnderIt
        }
        // A field that goes leaves the keyboard to the window. A SwiftUI view that goes leaves it to the hosting view around
        // it and the note, which does nothing with it.
        let hostingView = hasKeyboardWithoutField ? (window.firstResponder as? NSView).flatMap { holder in
            holder !== previousHolder && previousHolder.isDescendant(of: holder) ? holder : nil
        } : nil
        // The palette may go because its window does (a window closed with the quick switcher open). Nothing can refer
        // weakly to an object on its way out, the app is stopped if it tries, so the window is known by its identity.
        let windowIdentity = ObjectIdentifier(window)
        // After the palette's field has left the window, and after what the palette opened asked for the keyboard.
        DispatchQueue.main.async { [weak previousHolder, weak hostingView] in
            guard let previousHolder, let window = previousHolder.window, ObjectIdentifier(window) == windowIdentity else { return }
            let holder = window.firstResponder
            guard holder == nil || holder === window || holder === hostingView else { return }
            window.makeFirstResponder(previousHolder)
        }
    }

    /// The view with the keyboard; for a text field being typed in, the field rather than the editor every field shares.
    private static func keyboardHolder(in window: NSWindow) -> NSView? {
        if let fieldEditor = window.firstResponder as? NSTextView, fieldEditor.isFieldEditor { return fieldEditor.delegate as? NSView }
        return window.firstResponder as? NSView
    }
}
#endif
