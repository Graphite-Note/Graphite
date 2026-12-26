/**
 * File: PDFViewKeyCommands.swift
 * ------------------------------
 * Layer: UI
 * Description: The keys of a PDF on the iPad's keyboard: ⌘+, ⌘- and ⌘0 zoom its pages, the arrows turn them and ⌘ with an
 *              arrow goes to the first or last one, as in Preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.03
 * Date: 26/12/2026
 */

#if canImport(UIKit)
import PDFKit
import UIKit

/// What a key does to the PDF that has the keyboard.
enum PDFKeyAction: String, CaseIterable {
    case zoomIn, zoomOut, fitWidth, writingZoom, nextPage, previousPage, firstPage, lastPage

    /// How much larger or smaller one press makes the pages.
    static let zoomStep: CGFloat = 1.25

    struct Key {
        let input: String
        let modifiers: UIKeyModifierFlags
    }

    /// The first is the one the keyboard's list of shortcuts shows.
    var keys: [Key] {
        switch self {
        case .zoomIn: [Key(input: "+", modifiers: .command), Key(input: "=", modifiers: .command)]
        case .zoomOut: [Key(input: "-", modifiers: .command)]
        case .fitWidth: [Key(input: "0", modifiers: .command)]
        case .writingZoom: [Key(input: "0", modifiers: [.command, .alternate])]
        case .nextPage: [Key(input: UIKeyCommand.inputRightArrow, modifiers: []), Key(input: UIKeyCommand.inputDownArrow, modifiers: .alternate)]
        case .previousPage: [Key(input: UIKeyCommand.inputLeftArrow, modifiers: []), Key(input: UIKeyCommand.inputUpArrow, modifiers: .alternate)]
        case .firstPage: [Key(input: UIKeyCommand.inputUpArrow, modifiers: .command)]
        case .lastPage: [Key(input: UIKeyCommand.inputDownArrow, modifiers: .command)]
        }
    }

    var title: String {
        switch self {
        case .zoomIn: "Zoom In"
        case .zoomOut: "Zoom Out"
        case .fitWidth: "Fit Width"
        case .writingZoom: "Writing Zoom"
        case .nextPage: "Next Page"
        case .previousPage: "Previous Page"
        case .firstPage: "First Page"
        case .lastPage: "Last Page"
        }
    }

    /// The zoom for writing is offered once one is saved (`PDFWritingZoom`).
    var isOffered: Bool { self != .writingZoom || PDFWritingZoom().scale != nil }

    /// Zooming works while a text box of the page is typed in; the arrows move its cursor then.
    var worksWhileTyping: Bool {
        switch self {
        case .zoomIn, .zoomOut, .fitWidth, .writingZoom: true
        case .nextPage, .previousPage, .firstPage, .lastPage: false
        }
    }
}

extension GraphitePDFDisplayView {
    override var keyCommands: [UIKeyCommand]? {
        // PDFKit's own page view is a `UITextInput` for its text selection, so the fields are asked for by their classes.
        let responder = window.flatMap(FileUndoKeyResponder.firstResponder(in:))
        let isTyping = responder is UITextField || responder is UITextView
        let pdfKeyCommands = PDFKeyAction.allCases.filter { action in (!isTyping || action.worksWhileTyping) && action.isOffered }.flatMap { action in
            action.keys.enumerated().map { keyIndex, key in
                let keyCommand = UIKeyCommand(title: action.title, action: #selector(runPDFKeyCommand(_:)), input: key.input,
                                              modifierFlags: key.modifiers, propertyList: action.rawValue)
                // Before the menu bar's text size, which a PDF does not have, and before the scroll view's own arrows.
                keyCommand.wantsPriorityOverSystemBehavior = true
                if keyIndex > 0 { keyCommand.attributes = .hidden }
                return keyCommand
            }
        }
        return (super.keyCommands ?? []) + pdfKeyCommands
    }

    @objc private func runPDFKeyCommand(_ keyCommand: UIKeyCommand) {
        guard let action = (keyCommand.propertyList as? String).flatMap(PDFKeyAction.init(rawValue:)) else { return }
        perform(keyAction: action)
    }

    func perform(keyAction: PDFKeyAction) {
        switch keyAction {
        case .zoomIn: zoom(to: scaleFactor * PDFKeyAction.zoomStep)
        case .zoomOut: zoom(to: scaleFactor / PDFKeyAction.zoomStep)
        case .fitWidth: fitWidth()
        case .writingZoom: showWritingZoom()
        case .nextPage: if canGoToNextPage { goToNextPage(nil) }
        case .previousPage: if canGoToPreviousPage { goToPreviousPage(nil) }
        case .firstPage: goToFirstPage(nil)
        case .lastPage: goToLastPage(nil)
        }
    }

    private func zoom(to scale: CGFloat) {
        // A zoom of the person's own: PDFKit no longer fits the pages by itself, as after a pinch.
        autoScales = false
        scaleFactor = min(max(scale, minScaleFactor), maxScaleFactor)
        zoomPercentage.show()
    }
}
#endif
