/**
 * File: LinkContextMenu.swift
 * ---------------------------
 * Layer: UI
 * Description: On the iPad, a long press or a right click on a link to a note shows the linked note's preview above a menu of
 *              Open, Open in New Tab and Open to the Right, lifting only the link out of the text.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import UIKit

/// A note link under a press: what it names, and where it is written.
struct PressedNoteLink: Equatable {
    let target: String
    let isWiki: Bool
    /// The whole link in the note, brackets included, in UTF-16 code units.
    let range: NSRange
}

/// The context menu of the links of a note's text view. The press starts only on a link a tap would follow (`link`); anywhere
/// else the interaction gives no menu, and the text's own touches go on as before. The system lifts what `UITargetedPreview`
/// names, here the lines the link is drawn on, and shows `preview` above the menu.
@MainActor
final class LinkContextMenu: NSObject, UIContextMenuInteractionDelegate {
    private weak var textView: UITextView?
    private let link: (CGPoint) -> PressedNoteLink?
    private let open: (_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void
    private let otherSideTitle: () -> String
    private let preview: (PressedNoteLink) -> UIViewController?
    private var pressedLink: PressedNoteLink?

    /// - Parameters:
    ///   - link: The note link a tap at a point of the text view follows; nil elsewhere.
    ///   - open: Opens the link where the menu's entry says.
    ///   - otherSideTitle: The window's wording for the side of its split the note is not on.
    ///   - preview: The note's preview, shown above the menu; nil shows the menu alone.
    init(textView: UITextView, link: @escaping (CGPoint) -> PressedNoteLink?,
         open: @escaping (_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void,
         otherSideTitle: @escaping () -> String, preview: @escaping (PressedNoteLink) -> UIViewController?) {
        self.textView = textView
        self.link = link
        self.open = open
        self.otherSideTitle = otherSideTitle
        self.preview = preview
        super.init()
        textView.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let pressed = link(location) else { return nil }
        pressedLink = pressed
        return UIContextMenuConfiguration(identifier: nil, previewProvider: { [preview] in preview(pressed) }, actionProvider: { [open, otherSideTitle] _ in
            UIMenu(children: LinkMenuEntry.entries(offersOtherSide: true).map { entry in
                UIAction(title: entry.title(otherSideTitle: otherSideTitle()), image: UIImage(systemName: entry.systemImage)) { _ in
                    open(pressed.target, pressed.isWiki, entry.placement)
                }
            })
        })
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        linkPreview()
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        linkPreview()
    }

    /// The text view cut to the lines of the pressed link, so that the link and not the whole note is lifted.
    private func linkPreview() -> UITargetedPreview? {
        guard let textView, let pressedLink,
              let start = textView.position(from: textView.beginningOfDocument, offset: pressedLink.range.location),
              let end = textView.position(from: start, offset: pressedLink.range.length),
              let textRange = textView.textRange(from: start, to: end) else { return nil }
        let lineRects = textView.selectionRects(for: textRange).map(\.rect).filter { rect in !rect.isEmpty && !rect.isNull && !rect.isInfinite }
        guard !lineRects.isEmpty else { return nil }
        return UITargetedPreview(view: textView, parameters: UIPreviewParameters(textLineRects: lineRects.map { rect in NSValue(cgRect: rect) }))
    }
}
#endif
