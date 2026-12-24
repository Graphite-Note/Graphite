/**
 * File: NoteWordCountDisplay.swift
 * --------------------------------
 * Layer: UI
 * Description: The note's word and character counts: under the window's title, or in ••• where the bars stand on the
 *              side.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

/// The counts of the note in a pane, kept apart from the pane so that typing does not rebuild it.
@MainActor @Observable final class NoteWordCount {
    private(set) var counts: NoteTextCounts?
    /// The note `counts` were made of: another note's are not shown, and its first count does not wait for a pause.
    private(set) var countedPath: VaultPath?

    func take(_ newCounts: NoteTextCounts, of path: VaultPath) {
        if newCounts != counts { counts = newCounts }
        if countedPath != path { countedPath = path }
    }

    /// The counts in words, nil until the note at `path` is counted.
    func summary(of path: VaultPath, isCompactWidth: Bool) -> String? {
        countedPath == path ? counts?.summary(isCompactWidth: isCompactWidth) : nil
    }
}

/// The note's word and character counts, as Obsidian's Word count plugin shows them: under
/// the window's title, as its subtitle. A phone shows only the words, which fit beside the
/// title's width.
struct NoteWordCountDisplay: ViewModifier {
    let session: MarkdownSession
    let count: NoteWordCount
    let isCounted: Bool
    /// False where the bars stand on the side and ••• has the counts (`NoteWordCountMenuLine`).
    let isInTheBar: Bool
    let isCompactWidth: Bool

    func body(content: Content) -> some View {
        // The text is read by the counter behind the note, not here: the subtitle set again
        // at every keystroke laid out the window's toolbar again and rebuilt its menus.
        // Always the same view, with an empty subtitle when there is nothing to show:
        // switching between the note with and without a subtitle made SwiftUI build the
        // note's editor again, losing its cursor and revealed markup.
        let subtitle = isCounted && isInTheBar ? count.summary(of: session.path, isCompactWidth: isCompactWidth) ?? "" : ""
        content.navigationSubtitle(Text(subtitle))
            #if os(macOS)
            .background { WindowsMenuTitle(subtitle: subtitle) }
            #endif
            .background { WordCounter(session: session, isCounted: isCounted, count: count) }
    }

    /// Counts the note once typing pauses.
    private struct WordCounter: View {
        let session: MarkdownSession
        let isCounted: Bool
        let count: NoteWordCount
        /// How long typing must pause before the note is counted again.
        private static let typingPause = Duration.milliseconds(300)

        var body: some View {
            Color.clear.task(id: isCounted ? NoteTextSource(path: session.path, text: session.exactText) : nil) {
                guard isCounted else { return }
                // The first count, when the note opens, does not wait for a pause.
                if count.counts != nil, count.countedPath == session.path {
                    do { try await Task.sleep(for: Self.typingPause) } catch { return }
                }
                let textToCount = session.text
                let newCounts = await Task.detached(priority: .utility) { NoteTextCounts(countingBodyOf: textToCount) }.value
                guard !Task.isCancelled else { return }
                count.take(newCounts, of: session.path)
            }
        }
    }
}

/// The counts as a line of the note's menu.
struct NoteWordCountMenuLine: View {
    let count: NoteWordCount
    let path: VaultPath

    var body: some View {
        if let summary = count.summary(of: path, isCompactWidth: false) { Section { Text(summary) } }
    }
}

/// A note's words and characters as Obsidian's status bar counts them: after the frontmatter,
/// words by Obsidian's own rule (`NoteWordCountRule`), characters as a person sees them (an
/// emoji is one, where Obsidian counts the two halves of its UTF-16 pair).
struct NoteTextCounts: Equatable, Sendable {
    let wordCount: Int
    let characterCount: Int

    /// Counts the text after the frontmatter, without parsing Markdown.
    init(countingBodyOf text: String) {
        let source = text as NSString
        let body = source.substring(from: FrontmatterLocator.length(in: source))
        wordCount = NoteWordCountRule.wordCount(in: body)
        characterCount = body.count
    }

    /// "228 words · 1,331 characters", or the words alone in a compact width.
    func summary(isCompactWidth: Bool) -> String {
        let words = wordCount == 1 ? "1 word" : "\(wordCount.formatted()) words"
        let characters = characterCount == 1 ? "1 character" : "\(characterCount.formatted()) characters"
        return isCompactWidth ? words : "\(words) · \(characters)"
    }
}
