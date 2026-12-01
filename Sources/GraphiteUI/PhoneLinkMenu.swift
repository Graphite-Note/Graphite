/**
 * File: PhoneLinkMenu.swift
 * -------------------------
 * Layer: UI
 * Description: On the iPhone, a long press on a link in a note offers Open and Open in New Tab, the touch way to what
 *              ⌘-tap does with a keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import UIKit

/// The entries of a link's long-press menu on the phone, in order.
enum PhoneLinkMenuEntry: CaseIterable {
    case open, openInNewTab

    var title: String {
        switch self {
        case .open: "Open"
        case .openInNewTab: "Open in New Tab"
        }
    }

    var systemImage: String {
        switch self {
        case .open: "arrow.up.forward.square"
        case .openInNewTab: VaultEntryAction.openInNewTab.systemImage
        }
    }

    var placement: TabPlacement {
        switch self {
        case .open: .currentTab
        case .openInNewTab: .newTab
        }
    }
}

/// A long press on a link to a note shows the link's menu at the finger. The press starts only on a link a tap would
/// follow (`link`), and sooner than the text view's own long press (which selects a word), so elsewhere the text
/// behaves as before. The menu is the system's edit menu, presented by its own interaction on the text view.
@MainActor
final class PhoneLinkMenu: NSObject, UIGestureRecognizerDelegate, @preconcurrency UIEditMenuInteractionDelegate {
    /// The note link a tap at the point follows, with whether it is a wikilink; nil elsewhere.
    private let link: (CGPoint) -> (target: String, isWiki: Bool)?
    private let open: (_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void
    private var menuInteraction: UIEditMenuInteraction?
    private var pressedLink: (target: String, isWiki: Bool)?

    /// Shorter than the text view's own long press, so a press on a link opens its menu rather than selecting.
    static let pressDuration: TimeInterval = 0.4

    init(textView: UITextView, link: @escaping (CGPoint) -> (target: String, isWiki: Bool)?,
         open: @escaping (_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void) {
        self.link = link
        self.open = open
        super.init()
        let interaction = UIEditMenuInteraction(delegate: self)
        textView.addInteraction(interaction)
        menuInteraction = interaction
        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        recognizer.minimumPressDuration = Self.pressDuration
        recognizer.delegate = self
        textView.addGestureRecognizer(recognizer)
    }

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, let view = recognizer.view else { return }
        let point = recognizer.location(in: view)
        guard let pressedLink = link(point) else { return }
        self.pressedLink = pressedLink
        UISelectionFeedbackGenerator(view: view).selectionChanged(at: point)
        menuInteraction?.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let view = gestureRecognizer.view else { return false }
        return link(gestureRecognizer.location(in: view)) != nil
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let pressedLink else { return nil }
        return UIMenu(children: PhoneLinkMenuEntry.allCases.map { entry in
            UIAction(title: entry.title, image: UIImage(systemName: entry.systemImage)) { [open] _ in
                open(pressedLink.target, pressedLink.isWiki, entry.placement)
            }
        })
    }
}
#endif
