/**
 * File: MarkdownTextViewKeyboardPanels.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The iPhone's writing panels in the keyboard's place: the note's text view, or the table cell's editor
 *              inside it, takes a panel as its input view, and a tap on the text, or the keyboard going away, brings the
 *              keyboard back. The panel rises over the keys and sinks before they return.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit

extension MarkdownTextView {
    /// The text view a panel stands in for: a table cell's editor inside the note while it has the keyboard, else the
    /// note's own text.
    var keyboardPanelTarget: UITextView {
        if let cellEditor = TableCellTextField.focusedField, cellEditor.isFirstResponder, cellEditor.isDescendant(of: self) { return cellEditor }
        return self
    }

    /// The note's text view around `view`, as a table cell's editor sits inside it.
    static func enclosing(_ view: UIView) -> MarkdownTextView? {
        sequence(first: view.superview) { candidate in candidate?.superview }.lazy.compactMap { candidate in candidate as? MarkdownTextView }.first
    }

    /// Shows a writing panel where the keyboard is, or the keyboard again for nil. The panel is the input view of the
    /// text view that has the keyboard (the note's, or a table cell's editor), so the note keeps the keyboard's room and
    /// does not move; that text view stays the first responder, its cursor and selection in sight.
    func showKeyboardPanel(_ panel: UIView?) {
        let host = panel == nil ? (keyboardPanelHost ?? self) : keyboardPanelTarget
        if let previousHost = keyboardPanelHost, previousHost !== host {
            previousHost.inputView = nil
            if previousHost.isFirstResponder { previousHost.reloadInputViews() }
        }
        keyboardPanelHost = panel == nil ? nil : host
        guard let panel else { return sinkKeyboardPanel(of: host) }
        // One that was sinking comes back up.
        guard host.inputView !== panel else { return KeyboardPanelMotion.settle(panel) }
        host.inputView = panel
        guard host.isFirstResponder else { return }
        host.reloadInputViews()
        KeyboardPanelMotion.raise(panel)
    }

    /// Sinks the panel `host` shows and then brings the keyboard back, unless a panel was asked for again meanwhile.
    private func sinkKeyboardPanel(of host: UITextView) {
        guard let panel = host.inputView else { return }
        let restore = { [weak self, weak host] in
            guard let self, let host, host.inputView === panel, keyboardPanelHost !== host else { return }
            host.inputView = nil
            if host.isFirstResponder { host.reloadInputViews() }
            KeyboardPanelMotion.settle(panel)
        }
        guard host.isFirstResponder, panel.window != nil else { return restore() }
        KeyboardPanelMotion.lower(panel, completion: restore)
    }

    /// A tap on the text while a panel is up: the keyboard comes back, and the bar's lit button goes out.
    @objc func returnToKeyboardFromPanel() {
        guard keyboardPanelHost != nil else { return }
        builtPhoneKeyboardBar?.showKeyboard()
    }

    /// The text gave up the keyboard with a panel up (Hide Keyboard, another field): the next time it is edited the
    /// keyboard shows, not the panel.
    func keyboardPanelDidClose() {
        keyboardPanelHost?.inputView = nil
        keyboardPanelHost = nil
        builtPhoneKeyboardBar?.panelDidClose()
    }

    /// A table cell's editor took the keyboard. A panel whose text view no longer has the keyboard is closed first: an
    /// undo or a table command builds the table's cell editors again, and the editor that held the panel leaves the
    /// window before it ends editing, so its own end is not heard here (the block button stayed lit over the keyboard,
    /// seen in the simulator on 2026-12-03).
    func keyboardPanelTargetDidBeginEditing() {
        if builtPhoneKeyboardBar?.shownPanel != nil, keyboardPanelHost?.isFirstResponder != true { keyboardPanelDidClose() }
        builtPhoneKeyboardBar?.noteDidChange()
    }

    /// A table cell's editor gave up the keyboard: its panel closes, and the bar reads the note's cursor again.
    func keyboardPanelHostDidEndEditing(_ cellEditor: UITextView) {
        if keyboardPanelHost === cellEditor { keyboardPanelDidClose() }
        builtPhoneKeyboardBar?.noteDidChange()
    }
}

/// How a panel comes and goes: what is on it moves a little way up from the bar, or back down, as it fades. Under Reduce
/// Motion it only fades. The panel itself stays where the keyboard's room is, so the note does not move.
@MainActor
enum KeyboardPanelMotion {
    /// How far the panel's content travels.
    static let offset: CGFloat = 44

    static func raise(_ panel: UIView) {
        place(panel, isShown: false)
        UIView.animate(GraphiteMotion.spring(for: .control)) { settle(panel) }
    }

    static func lower(_ panel: UIView, completion: @escaping () -> Void) {
        let arrive = SpringArrival.once(completion)
        SpringArrival.whenSettled(.control, arrive)
        UIView.animate(GraphiteMotion.spring(for: .control), changes: { place(panel, isShown: false) }, completion: arrive)
    }

    static func settle(_ panel: UIView) {
        place(panel, isShown: true)
    }

    private static func place(_ panel: UIView, isShown: Bool) {
        let transform = isShown || GraphiteMotion.isReduced ? CGAffineTransform.identity : CGAffineTransform(translationX: 0, y: offset)
        for content in panel.subviews {
            content.transform = transform
            content.alpha = isShown ? 1 : 0
        }
    }
}

/// The tap on the note's text that brings the keyboard back while a panel stands in its place. It recognizes beside the
/// text view's own taps, which still place the cursor, and only while a panel is up.
@MainActor
final class KeyboardPanelReturnTap: NSObject, UIGestureRecognizerDelegate {
    private weak var textView: MarkdownTextView?
    private(set) var recognizer: UITapGestureRecognizer?

    func install(on textView: MarkdownTextView) {
        self.textView = textView
        let recognizer = UITapGestureRecognizer(target: textView, action: #selector(MarkdownTextView.returnToKeyboardFromPanel))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        textView.addGestureRecognizer(recognizer)
        self.recognizer = recognizer
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        textView?.keyboardPanelHost != nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}
#endif
