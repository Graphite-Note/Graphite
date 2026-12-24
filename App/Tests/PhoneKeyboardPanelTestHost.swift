/**
 * File: PhoneKeyboardPanelTestHost.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A window for hosted tests of the iPhone's writing panels: the keyboard bar over a note held as text, the
 *              panel shown where the keyboard would be on the keyboard's grey, the panels' keys found by their names,
 *              and pictures of the window.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// The bar in a window of its own, its note a string whose edits are made as the editor makes them.
@MainActor
final class PhoneKeyboardPanelTestHost {
    /// The width of a phone held upright, unless a test asks for another display's.
    private let width: CGFloat
    private(set) var window: UIWindow?
    private(set) var bar: PhoneKeyboardBar?
    var noteText: NSString = ""
    var noteSelection = NSRange(location: 0, length: 0)
    private(set) var ranCommands: [EditorCommand] = []

    init(width: CGFloat = 402) { self.width = width }

    /// The bar over a note, in light or dark; its commands edit `noteText` as the editor would.
    func showBar(style: UIUserInterfaceStyle = .light, actions: EditorActions = EditorActions(), accent: UIColor = .systemPurple) throws -> PhoneKeyboardBar {
        window?.isHidden = true
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 520)
        window.overrideUserInterfaceStyle = style
        window.traitOverrides.horizontalSizeClass = .compact
        let controller = UIViewController()
        controller.view.backgroundColor = .systemBackground
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        let view = controller.view!
        let bar = PhoneKeyboardBar(actions: actions, accent: accent, feedback: KeyboardBarFeedback(click: {}, playsHaptics: false),
                                   readNote: { [unowned self] in (noteText, noteSelection) },
                                   presentPanel: { [weak self] panel in self?.showInPlaceOfTheKeyboard(panel) }) { [weak self] command in
            self?.run(command)
        }
        bar.frame = CGRect(x: 0, y: 100, width: width, height: PhoneKeyboardBar.height)
        view.addSubview(bar)
        bar.layoutIfNeeded()
        self.bar = bar
        return bar
    }

    func setNote(_ text: String, cursorAfter prefix: String) {
        noteText = text as NSString
        noteSelection = NSRange(location: noteText.range(of: prefix).location + (prefix as NSString).length, length: 0)
        bar?.noteDidChange()
    }

    func close() {
        window?.isHidden = true
        window = nil
        bar = nil
    }

    /// A key of a panel, shown: the block pad keeps what it does not show hidden.
    func key(_ label: String, in view: UIView) throws -> UIButton {
        try XCTUnwrap(Self.descendants(of: view).first { button in button.accessibilityLabel == label && Self.isShown(button, in: view) }, label)
    }

    /// Every key with the label that is on the panels' visible part.
    func shownKeys(_ label: String, in view: UIView) -> [UIButton] {
        Self.descendants(of: view).filter { button in
            button.accessibilityLabel == label && Self.isShown(button, in: view) && view.bounds.contains(button.convert(button.bounds, to: view))
        }
    }

    func picture() -> UIImage? {
        guard let window else { return nil }
        return UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
    }

    private func run(_ command: EditorCommand) {
        ranCommands.append(command)
        guard let edit = MarkdownEditing.edit(for: command, in: noteText, selection: noteSelection, indentUnit: "\t") else { return }
        noteText = noteText.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        noteSelection = edit.selectionAfter
    }

    /// The panel below the bar on the keyboard's grey, where the keyboard would be.
    private func showInPlaceOfTheKeyboard(_ panel: UIView?) {
        guard let view = window?.rootViewController?.view else { return }
        for subview in view.subviews where subview.accessibilityIdentifier == "keyboard place" { subview.removeFromSuperview() }
        guard let panel else { return }
        let height = panel.intrinsicContentSize.height
        let keyboardPlace = UIView(frame: CGRect(x: 0, y: 100 + PhoneKeyboardBar.height, width: width, height: height))
        keyboardPlace.accessibilityIdentifier = "keyboard place"
        keyboardPlace.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.83, blue: 0.86, alpha: 1)
        }
        panel.translatesAutoresizingMaskIntoConstraints = true
        panel.frame = keyboardPlace.bounds
        keyboardPlace.addSubview(panel)
        view.addSubview(keyboardPlace)
        keyboardPlace.layoutIfNeeded()
    }

    private static func isShown(_ view: UIView, in container: UIView) -> Bool {
        var current: UIView? = view
        while let candidate = current, candidate !== container {
            if candidate.isHidden { return false }
            current = candidate.superview
        }
        return true
    }

    private static func descendants(of view: UIView) -> [UIButton] {
        view.subviews.flatMap { child in ((child as? UIButton).map { [$0] } ?? []) + descendants(of: child) }
    }
}
#endif
