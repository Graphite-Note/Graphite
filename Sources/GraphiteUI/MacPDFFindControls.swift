/**
 * File: MacPDFFindControls.swift
 * ------------------------------
 * Layer: UI
 * Description: The Mac's search of a PDF: the toolbar's Find in PDF button, the find bar over the pages with its
 *              field, which match is shown of how many drawn inside it, Previous, Next and Done, and the Edit menu's
 *              Find in PDF, Find Next and Find Previous.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import GraphiteCore

/// The toolbar's Find in PDF. A button and not a field: a field here left the vault's own search no room in a
/// 1,200-point window, which folded to a button whenever a PDF was in front.
struct PDFFindToolbarButton: View {
    let finder: MacPDFTextFinder

    var body: some View {
        Button("Find in PDF", toolbarSymbol: "doc.text.magnifyingglass") { finder.isBarShown ? finder.closeBar() : finder.showBar() }
            .help("Find in PDF", command: .findInNote)
    }
}

/// The find bar at the top trailing corner of the pages, over them, so showing it moves no page. It keeps one width: the
/// count is drawn inside the field.
struct PDFFindBar: View {
    let finder: MacPDFTextFinder

    /// Wide enough for a few words and the count.
    static let fieldWidth: CGFloat = 220
    private static let buttonSize: CGFloat = 24

    var body: some View {
        HStack(spacing: 6) {
            PDFFindSearchField(finder: finder)
                .frame(width: Self.fieldWidth)
            matchButton("Find Previous", systemImage: "chevron.up", direction: .backward, command: .findPreviousInPDF)
            matchButton("Find Next", systemImage: "chevron.down", direction: .forward, command: .findNextInPDF)
            Button("Done") { finder.closeBar() }
                .buttonStyle(.borderless)
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        // Not glass: over a white page in dark appearance it turned grey under the field's pale text.
        .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
        .overlay { Capsule().strokeBorder(.separator) }
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .padding(12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Find in PDF")
    }

    private func matchButton(_ title: String, systemImage: String, direction: PDFFindDirection, command: GraphiteCommand) -> some View {
        Button(title, systemImage: systemImage) { finder.showMatch(direction) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(width: Self.buttonSize, height: Self.buttonSize)
            .contentShape(Rectangle())
            .disabled(finder.matchCount == 0)
            .help(title, command: command)
    }
}

/// AppKit's search field with the search's status drawn at its end (`PDFFindSearchFieldCell`).
final class PDFFindSearchFieldView: NSSearchField {
    override class var cellClass: AnyClass? {
        get { PDFFindSearchFieldCell.self }
        set { super.cellClass = newValue }
    }

    weak var finder: MacPDFTextFinder?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { finder?.fieldDidArrive() }
    }

    /// Which match is shown of how many, or "Not found"; nil while nothing is searched.
    var statusText: String? {
        get { (cell as? PDFFindSearchFieldCell)?.statusText }
        set {
            guard let cell = cell as? PDFFindSearchFieldCell, cell.statusText != newValue else { return }
            cell.statusText = newValue
            setAccessibilityValueDescription(newValue)
            // The text being typed takes the room the status leaves.
            if let editor = currentEditor() {
                let selection = editor.selectedRange
                cell.select(withFrame: bounds, in: self, editor: editor, delegate: self, start: selection.location, length: selection.length)
            }
            needsDisplay = true
        }
    }
}

/// A search field's cell that draws a status at the end of the field, before the clear button,
/// as Safari's and Xcode's find fields show their count, and keeps the typed text out of its room.
final class PDFFindSearchFieldCell: NSSearchFieldCell {
    var statusText: String?

    /// The room between the typed text and the status.
    private static let statusGap: CGFloat = 6

    private var statusAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]
    }

    private var statusSize: CGSize {
        guard let statusText else { return .zero }
        return (statusText as NSString).size(withAttributes: statusAttributes)
    }

    override func searchTextRect(forBounds rect: NSRect) -> NSRect {
        var textRect = super.searchTextRect(forBounds: rect)
        guard statusText != nil else { return textRect }
        textRect.size.width = max(0, textRect.width - ceil(statusSize.width) - Self.statusGap)
        return textRect
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        super.draw(withFrame: cellFrame, in: controlView)
        guard let statusText else { return }
        let fullTextRect = super.searchTextRect(forBounds: cellFrame)
        let size = statusSize
        let origin = NSPoint(x: fullTextRect.maxX - ceil(size.width), y: cellFrame.midY - size.height / 2)
        (statusText as NSString).draw(at: origin, withAttributes: statusAttributes)
    }
}

/// The find bar's search field: AppKit's, with its magnifying glass and clear button. It searches
/// as it is typed in; Return goes to the next match, Shift-Return to the previous one, and Escape
/// closes the bar and gives the keyboard back to the pages.
struct PDFFindSearchField: NSViewRepresentable {
    let finder: MacPDFTextFinder

    func makeNSView(context: Context) -> PDFFindSearchFieldView {
        let field = PDFFindSearchFieldView()
        // Not "Search": the window's own search is the vault's.
        field.placeholderString = "Find in PDF"
        field.setAccessibilityLabel("Find in PDF")
        field.stringValue = finder.query
        field.delegate = context.coordinator
        // The clear button sends the action with the field emptied, and no text change.
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchFieldChanged(_:))
        field.finder = finder
        finder.attach(field)
        return field
    }

    func updateNSView(_ field: PDFFindSearchFieldView, context: Context) {
        context.coordinator.finder = finder
        field.finder = finder
        finder.attach(field)
        field.statusText = finder.statusText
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
                finder.closeBar()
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
    /// Closes what lies over the PDF, whose find bar takes the keyboard.
    let uncoverDocuments: (() -> Void)?

    var body: some View {
        Button("Find in PDF…") {
            uncoverDocuments?()
            finder.showBar()
        }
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
