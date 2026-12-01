/**
 * File: MacPDFFindControls.swift
 * ------------------------------
 * Layer: UI
 * Description: The Mac PDF toolbar's search, as in Preview: the search field, which match is shown of how many,
 *              the previous and next buttons, and the Edit menu's Find in PDF, Find Next and Find Previous.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/11/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// The search at the end of a PDF's toolbar: the field, and while it has text, which match is
/// shown and the buttons to the previous and the next one.
struct PDFFindToolbarControls: View {
    let finder: MacPDFTextFinder

    /// Wide enough for a few words, as Preview's field is.
    private static let fieldWidth: CGFloat = 180

    var body: some View {
        HStack(spacing: 6) {
            if let status = finder.statusText {
                Text(status)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if finder.matchCount > 0 {
                Button("Previous Match", systemImage: "chevron.left") { finder.showMatch(.backward) }
                    .help("Previous Match (Shift-Return)")
                Button("Next Match", systemImage: "chevron.right") { finder.showMatch(.forward) }
                    .help("Next Match (Return)")
            }
            PDFFindSearchField(finder: finder)
                .frame(width: Self.fieldWidth)
        }
        .labelStyle(.iconOnly)
    }
}

/// The toolbar's search field: AppKit's, with its magnifying glass and clear button. It searches
/// as it is typed in; Return goes to the next match, Shift-Return to the previous one, and Escape
/// clears the search and gives the keyboard back to the pages.
struct PDFFindSearchField: NSViewRepresentable {
    let finder: MacPDFTextFinder

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        // Not "Search": the window's own search of the vault can sit beside it in the toolbar.
        field.placeholderString = "Find in PDF"
        field.setAccessibilityLabel("Find in PDF")
        field.stringValue = finder.query
        field.delegate = context.coordinator
        // The clear button sends the action with the field emptied, and no text change.
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchFieldChanged(_:))
        finder.attach(field)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.finder = finder
        finder.attach(field)
    }

    func makeCoordinator() -> Coordinator { Coordinator(finder: finder) }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        weak var finder: MacPDFTextFinder?

        init(finder: MacPDFTextFinder) { self.finder = finder }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            finder?.search(for: field.stringValue)
        }

        @objc func searchFieldChanged(_ field: NSSearchField) {
            finder?.search(for: field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            let isShiftHeld = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            return perform(commandSelector, in: control as? NSSearchField, isShiftHeld: isShiftHeld)
        }

        /// What the field does with a key its editor turned into a command: true when it was the finder's.
        func perform(_ commandSelector: Selector, in field: NSSearchField?, isShiftHeld: Bool) -> Bool {
            guard let finder else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                finder.showMatch(isShiftHeld ? .backward : .forward)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                field?.stringValue = ""
                finder.clear()
                finder.returnKeyboardToPages()
                return true
            default:
                return false
            }
        }
    }
}

/// The Edit menu's find items while a PDF is in front: Find in PDF on the key of Find in Note
/// (⌘F), which it replaces, then Find Next and Find Previous.
struct PDFFindMenuItems: View {
    let finder: MacPDFTextFinder
    let shortcut: (GraphiteCommand) -> KeyboardShortcut?

    var body: some View {
        Button("Find in PDF…") { finder.focusSearchField() }
            .keyboardShortcut(shortcut(.findInNote))
        Button("Find Next") { finder.showMatch(.forward) }
            .keyboardShortcut(shortcut(.findNextInPDF))
            .disabled(finder.matchCount == 0)
        Button("Find Previous") { finder.showMatch(.backward) }
            .keyboardShortcut(shortcut(.findPreviousInPDF))
            .disabled(finder.matchCount == 0)
    }
}
#endif
