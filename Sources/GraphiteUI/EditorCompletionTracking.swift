/**
 * File: EditorCompletionTracking.swift
 * ------------------------------------
 * Layer: UI
 * Description: What a note editor remembers about the suggestions at its cursor, on the iPad and the Mac alike.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// What an editor remembers about the suggestions at its cursor, the same on the iPad and
/// the Mac: the text revision the open suggestions were found at, the change community
/// plugins last heard of, and the revisions of accepted suggestions whose edits are still
/// being made. Those edits arrive after asynchronous work and are moved past typing that
/// happened meanwhile.
struct EditorCompletionTracking {
    /// The text and cursor community plugins last heard of.
    private struct PluginEditorState: Equatable {
        let textRevision: Int
        let cursor: Int
    }

    private var openSuggestionsRevision: Int?
    private var lastPluginEditorState: PluginEditorState?
    /// The revision plugins answered with suggestions for.
    private var pluginSuggestionRevision: Int?
    private var acceptedSuggestionRevisions: [Int] = []
    /// The choices heard of so far, so each is recorded once however often the text changes while its edits are prepared.
    private var recordedChoiceCount = 0
    /// Where the `/` of the slash commands now open is.
    private var openSlashLocation: Int?
    /// Only a few are kept: the edits use the latest.
    private static let maximumAcceptedSuggestionRevisions = 8

    /// A suggestion chosen since the last update (`CompletionModel.choiceCount`) has its edits on the way, which belong to
    /// the revision the suggestions were found at. The list may still be open: it stays until the edits are in the note.
    mutating func recordAcceptedSuggestion(choiceCount: Int) {
        guard choiceCount != recordedChoiceCount else { return }
        recordedChoiceCount = choiceCount
        guard let openSuggestionsRevision else { return }
        acceptedSuggestionRevisions.append(openSuggestionsRevision)
        if acceptedSuggestionRevisions.count > Self.maximumAcceptedSuggestionRevisions { acceptedSuggestionRevisions.removeFirst() }
        self.openSuggestionsRevision = nil
    }

    /// What to suggest at `cursor`: a link or tag Graphite completes, then the slash commands
    /// when they are offered, else what community plugins suggest. Plugins hear each change
    /// and cursor move once; asking again for the same, as scrolling does, keeps their last answer.
    /// - Parameters:
    ///   - followsTyping: Whether the question follows a change the person typed, which alone
    ///     opens the slash commands.
    ///   - blockContext: The block a line starting at the given location is in, from the
    ///     editor's styling checkpoints; read from the top of the note when nil.
    mutating func context(in source: NSString, cursor: Int, textRevision: Int, offersSlashCommands: Bool = false, followsTyping: Bool = false,
                          blockContext: ((Int) -> MarkdownBlockContext)? = nil, pluginEditorDidChange: (() -> Int?)?) -> CompletionContext? {
        if let context = LinkCompletion.context(in: source, cursor: cursor) {
            openSlashLocation = nil
            return context
        }
        if offersSlashCommands,
           let slashContext = slashCommandContext(in: source, cursor: cursor, followsTyping: followsTyping, blockContext: blockContext) {
            return slashContext
        }
        guard let pluginEditorDidChange else { return nil }
        let state = PluginEditorState(textRevision: textRevision, cursor: cursor)
        if state != lastPluginEditorState {
            lastPluginEditorState = state
            pluginSuggestionRevision = pluginEditorDidChange()
        }
        return pluginSuggestionRevision.map { revision in CompletionContext.pluginSuggestion(revision: revision) }
    }

    /// The slash commands for a `/` being typed. As in Obsidian, they open only on typing, so
    /// placing the cursor after a `/` already written opens nothing, and stay open while the
    /// cursor moves within the same query.
    private mutating func slashCommandContext(in source: NSString, cursor: Int, followsTyping: Bool,
                                              blockContext: ((Int) -> MarkdownBlockContext)?) -> CompletionContext? {
        let query = blockContext.map { blockContext in SlashCommandTrigger.query(in: source, cursor: cursor, blockContext: blockContext) }
            ?? SlashCommandTrigger.query(in: source, cursor: cursor)
        guard let query,
              followsTyping || openSlashLocation == query.replacementRange.location else {
            openSlashLocation = nil
            return nil
        }
        openSlashLocation = query.replacementRange.location
        return .slashCommand(query)
    }

    /// Records the revision the suggestions now open were found at, or that none are open.
    mutating func listDidUpdate(isOpen: Bool, at textRevision: Int) {
        openSuggestionsRevision = isOpen ? textRevision : nil
    }

    /// Forgets the open suggestions without accepting them, as Escape closes them.
    mutating func forgetOpenSuggestions() {
        openSuggestionsRevision = nil
        openSlashLocation = nil
    }

    /// An accepted suggestion's edits, moved past what was typed since its suggestions were
    /// found; the edits themselves when nothing was. Nil when that typing changed the text
    /// they replace: a link without its `^id`, or a query replaced in the middle of new
    /// text, would corrupt the note.
    mutating func editsMovedPastTyping(_ edits: [MarkdownTextEdit], history: CharacterEditHistory) -> [MarkdownTextEdit]? {
        // The edits belong to the suggestion accepted last: suggestions are accepted one at a
        // time, and one whose edits could not be found leaves an older revision behind,
        // which would move these edits by typing they already account for.
        let baseRevision = acceptedSuggestionRevisions.last
        acceptedSuggestionRevisions.removeAll()
        guard let baseRevision else { return edits }
        var movedEdits: [MarkdownTextEdit] = []
        for edit in edits {
            guard let movedRange = history.replacedRange(edit.range, computedAt: baseRevision) else { return nil }
            let shift = movedRange.location - edit.range.location
            movedEdits.append(MarkdownTextEdit(range: movedRange, replacement: edit.replacement, selectionAfter: edit.selectionAfter.shifted(by: shift)))
        }
        return movedEdits
    }

    /// Whether the person typed on past what `edits` replace, or clicked elsewhere, while they were prepared: the cursor
    /// then stays with the person's text, and does not go back to the end of what was chosen.
    static func isCursor(_ selection: NSRange, outside edits: [MarkdownTextEdit]) -> Bool {
        guard let chosenRange = edits.last?.range else { return false }
        return selection.location < chosenRange.location || NSMaxRange(selection) > NSMaxRange(chosenRange)
    }

    /// Why an accepted suggestion's edits were not made.
    static let noteChangedMessage = "The note changed before the suggestion could be inserted. Choose it again."
}
