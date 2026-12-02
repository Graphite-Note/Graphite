/**
 * File: KeyboardBarItem.swift
 * ---------------------------
 * Layer: UI
 * Description: The buttons the iPhone's keyboard bar can show, the order and choice of them a person makes in
 *              Settings › Editor › Keyboard Bar, and where that choice is kept on the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import Observation

/// One button the iPhone's keyboard bar can show after its Add button. The cases are listed in
/// the bar's standard order: the five of the first page held upright (Undo, Heading, Bold, Italic and Checklist, among
/// the things most often added), then Link to Note (also in Add), the lists and Redo (also a long press on Undo), then
/// the rarer ones. The raw value is what is stored on the device, so a case keeps it.
enum KeyboardBarItem: String, CaseIterable, Identifiable {
    case undo, heading, bold, italic, task, linkToNote, bulletedList, numberedList, redo, template, tag, find
    case strikethrough, highlight, code, inlineMath, externalLink, outdent, indent, moveLineUp, moveLineDown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .undo: "Undo"
        case .redo: "Redo"
        case .heading: "Heading"
        case .bold: "Bold"
        case .italic: "Italic"
        case .linkToNote: "Link to Note"
        case .task: "Checklist"
        case .bulletedList: "Bulleted List"
        case .numberedList: "Numbered List"
        case .template: "Template"
        case .tag: "Tag"
        case .find: "Find in Note"
        case .strikethrough: "Strikethrough"
        case .highlight: "Highlight"
        case .code: "Code"
        case .inlineMath: "Math"
        case .externalLink: "Web Link"
        case .outdent: "Outdent"
        case .indent: "Indent"
        case .moveLineUp: "Move Line Up"
        case .moveLineDown: "Move Line Down"
        }
    }

    var systemImage: String {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .heading: "textformat.size"
        case .bold: "bold"
        case .italic: "italic"
        case .linkToNote: "link"
        case .task: "checklist"
        case .bulletedList: "list.bullet"
        case .numberedList: "list.number"
        case .template: "doc.on.doc"
        case .tag: "number"
        case .find: "magnifyingglass"
        case .strikethrough: "strikethrough"
        case .highlight: "highlighter"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .inlineMath: "function"
        case .externalLink: "link.badge.plus"
        case .outdent: "decrease.indent"
        case .indent: "increase.indent"
        case .moveLineUp: "arrow.up"
        case .moveLineDown: "arrow.down"
        }
    }

    /// What a tap runs on the note; nil for Heading, a menu of levels, and Template, which opens
    /// the template list through the pane.
    var command: EditorCommand? {
        switch self {
        case .undo: .undo
        case .redo: .redo
        case .heading, .template: nil
        case .bold: .bold
        case .italic: .italic
        case .linkToNote: .insertWikilink
        case .task: .task
        case .bulletedList: .bulletList
        case .numberedList: .numberedList
        case .tag: .insertTag
        case .find: .find
        case .strikethrough: .strikethrough
        case .highlight: .highlight
        case .code: .code
        case .inlineMath: .math
        case .externalLink: .insertMarkdownLink
        case .outdent: .outdent
        case .indent: .indent
        case .moveLineUp: .moveLinesUp
        case .moveLineDown: .moveLinesDown
        }
    }

    /// Whether a tap changes the note's text, which the keyboard's haptic marks; Undo and Redo do
    /// too, Find and Template only open something.
    var changesText: Bool { self != .find && self != .template && self != .heading }
}

/// The buttons the keyboard bar shows, in the order a person chose, and the ones hidden. Every
/// button keeps its place: the bar lays them out in this order and nothing pushes one aside.
struct KeyboardBarLayout: Equatable {
    private(set) var shownItems: [KeyboardBarItem]

    /// Every button, in the standard order.
    static let standard = KeyboardBarLayout(shownItems: KeyboardBarItem.allCases)

    init(shownItems: [KeyboardBarItem]) {
        var seen = Set<KeyboardBarItem>()
        self.shownItems = shownItems.filter { item in seen.insert(item).inserted }
    }

    /// Reads the stored choice. A button neither shown nor hidden there came with a later version of
    /// Graphite and is shown at the end; names Graphite no longer knows are skipped.
    init(storedShownItems: [String]?, storedHiddenItems: [String]?) {
        guard let storedShownItems else {
            self = .standard
            return
        }
        let shown = storedShownItems.compactMap(KeyboardBarItem.init(rawValue:))
        let hidden = Set((storedHiddenItems ?? []).compactMap(KeyboardBarItem.init(rawValue:)))
        let added = KeyboardBarItem.allCases.filter { item in !shown.contains(item) && !hidden.contains(item) }
        self.init(shownItems: shown + added)
    }

    /// The hidden buttons, in the standard order.
    var hiddenItems: [KeyboardBarItem] { KeyboardBarItem.allCases.filter { item in !shownItems.contains(item) } }

    var storedShownItems: [String] { shownItems.map(\.rawValue) }
    var storedHiddenItems: [String] { hiddenItems.map(\.rawValue) }

    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        shownItems.move(fromOffsets: source, toOffset: destination)
    }

    mutating func hide(_ item: KeyboardBarItem) {
        shownItems.removeAll { shownItem in shownItem == item }
    }

    /// Shows a hidden button at the end of the bar, where it takes no other button's place.
    mutating func show(_ item: KeyboardBarItem) {
        guard !shownItems.contains(item) else { return }
        shownItems.append(item)
    }
}

/// The keyboard bar's buttons as chosen on this device, kept in the app's preferences: a bar is
/// laid out for the hand and the screen it is used with, not for the vault.
@MainActor @Observable
final class KeyboardBarPreferences {
    private enum Key {
        static let shownItems = "GraphiteKeyboardBarShownItems"
        static let hiddenItems = "GraphiteKeyboardBarHiddenItems"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var layout: KeyboardBarLayout {
        didSet {
            guard layout != oldValue else { return }
            defaults.set(layout.storedShownItems, forKey: Key.shownItems)
            defaults.set(layout.storedHiddenItems, forKey: Key.hiddenItems)
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        layout = KeyboardBarLayout(storedShownItems: defaults.stringArray(forKey: Key.shownItems),
                                   storedHiddenItems: defaults.stringArray(forKey: Key.hiddenItems))
    }
}

/// Where the row comes to rest: the leading edge of the nearest button, so no button rests cut in half there.
enum KeyboardBarRowSnapping {
    static func restingOffset(for proposedOffset: CGFloat, buttonEdges: [CGFloat], maximumOffset: CGFloat) -> CGFloat {
        // The row's end is a resting place too, where the last button shows whole.
        if proposedOffset >= maximumOffset - 1 { return maximumOffset }
        guard let nearest = buttonEdges.min(by: { leftEdge, rightEdge in abs(leftEdge - proposedOffset) < abs(rightEdge - proposedOffset) })
        else { return max(proposedOffset, 0) }
        return min(max(nearest, 0), maximumOffset)
    }
}
