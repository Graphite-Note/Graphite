/**
 * File: ControlExplanation.swift
 * ------------------------------
 * Layer: UI
 * Description: What each of the main buttons does, in a title and one sentence written once: the bubble a long press
 *              shows on the iPhone and the iPad, the tooltip of the Mac and of an iPad's pointer, and the VoiceOver hint.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import SwiftUI

/// A button's name and one plain sentence about what it does.
struct ControlExplanation: Equatable, Hashable, Sendable {
    let title: String
    let detail: String
}

/// The main buttons of a note's screen, named as the screen names them.
extension ControlExplanation {
    static let reading = ControlExplanation(
        title: "Reading", detail: "Shows the note as a finished page. Tap links, tick boxes and open pictures.")
    static let livePreview = ControlExplanation(
        title: "Live Preview", detail: "Write in the note. Formatting shows as you type, and the marks appear on the line you edit.")
    static let source = ControlExplanation(
        title: "Source", detail: "Shows the note’s plain text, with every mark of its formatting.")
    static let linksAndOutline = ControlExplanation(
        title: "Links and Outline", detail: "Shows the notes that link to this one, the links it makes, and its headings.")
    static let inspector = ControlExplanation(
        title: "Inspector", detail: "Shows or hides the panel beside the note with its links, outline and graph.")
    static let findNote = ControlExplanation(
        title: "Find Note", detail: "Opens any note from a few letters of its name. Type > first to run a command.")
    static let allTabs = ControlExplanation(
        title: "Tabs", detail: "Shows the notes open in tabs, to switch between them or close them.")
    static let newNote = ControlExplanation(
        title: "New Note", detail: "Starts a new, empty note.")
    static let draw = ControlExplanation(
        title: "Draw", detail: "Starts a drawing at the cursor, or edits the drawing or picture there.")
    static let home = ControlExplanation(
        title: "Home", detail: "Goes to your files. Hold it to see this note in its folder.")
    static let undo = ControlExplanation(
        title: "Undo", detail: "Takes back the last change. Hold it to go back through many changes.")
    static let redo = ControlExplanation(
        title: "Redo", detail: "Puts back the change you took back. Hold it to go forward through many changes.")
    static let add = ControlExplanation(
        title: "Add", detail: "Adds a photo, a scan, a file, a link, a table or a drawing to the note.")
    static let commands = ControlExplanation(
        title: "Commands", detail: "Lists everything Graphite can do. Type a few letters to find a command.")
    static let linkToNote = ControlExplanation(
        title: "Link to Note", detail: "Links another note here: pick it by its name.")
    static let format = ControlExplanation(
        title: "Format", detail: "Bold, italic, highlight, text colour and the other styles of the selected words.")
    static let blocks = ControlExplanation(
        title: "Blocks", detail: "Turns the line into a heading, a list, a checklist, a quote or a table.")

    /// Every explanation, for the tests of the words.
    static let all: [ControlExplanation] = [
        reading, livePreview, source, linksAndOutline, inspector, findNote, allTabs, newNote, draw, home, undo, redo, add,
        commands, linkToNote, format, blocks
    ]

    /// The explanation of one of the three views.
    static func viewMode(_ mode: NoteViewMode) -> ControlExplanation {
        switch mode {
        case .reading: reading
        case .livePreview: livePreview
        case .source: source
        }
    }

    /// The tooltip: the name, then what the button does, as the Mac's help tags say it.
    var helpText: String { "\(title): \(detail)" }
}

extension View {
    /// Explains this button: its tooltip on the Mac and with an iPad's pointer, its VoiceOver hint, and on the iPhone and
    /// the iPad a bubble while a finger holds it (`ControlExplanations`), which then does not press it.
    /// - Parameters:
    ///   - showsOnLongPress: False for a button whose long press already does something (a menu, Back's history): it
    ///     keeps that, and only the tooltip and the hint are added.
    ///   - setsHelp: False for a button whose tooltip says more than the sentence, such as its keyboard shortcut.
    func explained(_ explanation: ControlExplanation, showsOnLongPress: Bool = true, setsHelp: Bool = true) -> some View {
        modifier(ControlExplanationModifier(explanation: explanation, showsOnLongPress: showsOnLongPress, setsHelp: setsHelp))
    }
}

private struct ControlExplanationModifier: ViewModifier {
    let explanation: ControlExplanation
    let showsOnLongPress: Bool
    let setsHelp: Bool

    // `setsHelp` is fixed where the button is made, so the content's identity never changes with it.
    func body(content: Content) -> some View {
        if setsHelp { explained(content.help(explanation.helpText)) } else { explained(content) }
    }

    private func explained(_ content: some View) -> some View {
        #if canImport(UIKit)
        content
            .accessibilityHint(explanation.detail)
            .background {
                if showsOnLongPress {
                    ControlExplanationMarker(explanation: explanation)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
        #else
        content.accessibilityHint(explanation.detail)
        #endif
    }
}
