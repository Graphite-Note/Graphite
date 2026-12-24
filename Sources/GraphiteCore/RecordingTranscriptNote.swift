/**
 * File: RecordingTranscriptNote.swift
 * -----------------------------------
 * Layer: Core
 * Description: The Markdown note a recording's transcript is written as, and its name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The note of a recording's transcript: the recording embedded, a line that says how the text was made, and a paragraph for
/// each passage, which starts with a link to its time in the recording. It is ordinary Markdown: Obsidian shows the time as a
/// link to the recording.
public struct RecordingTranscriptNote: Equatable, Sendable {
    /// The embed of the recording, as the vault writes embeds.
    public let recordingEmbed: String
    /// The recording as the vault's link format names it from the note, its extension included.
    public let recordingLinkTarget: String
    /// A sentence that says that the text was recognized on the device and may hold wrong words.
    public let introduction: String
    public let usesWikilinks: Bool

    public init(recordingEmbed: String, recordingLinkTarget: String, introduction: String, usesWikilinks: Bool) {
        self.recordingEmbed = recordingEmbed
        self.recordingLinkTarget = recordingLinkTarget
        self.introduction = introduction
        self.usesWikilinks = usesWikilinks
    }

    /// The name, without `.md`, of the note beside `recording`: the recording's own name and a word of its own, so it never
    /// takes the name of the note the recording was made in.
    public static func stem(forRecording recording: VaultPath) -> String { recording.stem + " Transcript" }

    public func markdown(of paragraphs: [TranscriptParagraph]) -> String {
        var blocks = [recordingEmbed, "*" + introduction + "*"]
        for paragraph in paragraphs {
            let time = MediaTimeFragment(seconds: paragraph.startSeconds)
            let link = FileFragmentLink.text(linkTarget: recordingLinkTarget, fragment: time.text, label: time.clockText, usesWikilinks: usesWikilinks)
            blocks.append(link + " " + Self.escaped(paragraph.text))
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    /// Recognized words as plain text of a note: what Markdown, Obsidian or a tag would read as a mark gets a backslash. A
    /// paragraph starts with its link, so nothing in it starts a line.
    static func escaped(_ text: String) -> String {
        let marks: Set<Character> = ["\\", "*", "_", "`", "$", "[", "]", "<", "~"]
        var result = ""
        var previous: Character?
        let characters = Array(text)
        for (position, character) in characters.enumerated() {
            let next = position + 1 < characters.count ? characters[position + 1] : nil
            let startsPair = (character == "=" || character == "%") && next == character && previous != character
            let startsTag = character == "#" && previous?.isWhitespace != false && next?.isWhitespace == false
            if marks.contains(character) || startsPair || startsTag { result.append("\\") }
            result.append(character)
            previous = character
        }
        return result
    }
}
