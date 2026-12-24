/**
 * File: RecordingTranscriptNoteTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A transcript's note embeds its recording, links each paragraph to its time, and shows recognized words as they are.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class RecordingTranscriptNoteTests: XCTestCase {
    private func note(target: String, usesWikilinks: Bool = true) -> RecordingTranscriptNote {
        RecordingTranscriptNote(recordingEmbed: "![[\(target)]]", recordingLinkTarget: target, introduction: "Made by a machine.", usesWikilinks: usesWikilinks)
    }

    func testTheNoteIsTheRecordingALineAndAParagraphForEachTime() {
        let text = note(target: "Meeting.m4a").markdown(of: [TranscriptParagraph(startSeconds: 0.4, text: "Good morning."),
                                                             TranscriptParagraph(startSeconds: 3_723.8, text: "The budget is next.")])
        XCTAssertEqual(text, """
            ![[Meeting.m4a]]

            *Made by a machine.*

            [[Meeting.m4a#t=0|0:00]] Good morning.

            [[Meeting.m4a#t=3723|1:02:03]] The budget is next.

            """)
    }

    func testAVaultWithMarkdownLinksAndANameNoWikilinkHoldsGetMarkdownLinks() {
        let paragraph = [TranscriptParagraph(startSeconds: 83, text: "Yes.")]
        XCTAssertTrue(note(target: "My Talk.m4a", usesWikilinks: false).markdown(of: paragraph).contains("[1:23](My%20Talk.m4a#t=83) Yes."))
        XCTAssertTrue(note(target: "Talk #2.m4a").markdown(of: paragraph).contains("[1:23](Talk%20%232.m4a#t=83) Yes."))
    }

    /// The links a transcript writes are links Graphite reads: the file, then the time.
    func testTheWrittenLinksReadBackAsTheRecordingAndTheTime() throws {
        for usesWikilinks in [true, false] {
            let text = note(target: "My Talk.m4a", usesWikilinks: usesWikilinks).markdown(of: [TranscriptParagraph(startSeconds: 83, text: "Yes.")])
            let line = try XCTUnwrap(text.split(separator: "\n").last.map(String.init))
            let link = try XCTUnwrap(LinkLocator.links(in: line).first?.link)
            guard case .note(let target, let isWiki) = link else { return XCTFail("\(link) is no link to a file.") }
            XCTAssertEqual(isWiki, usesWikilinks)
            let fragment = try XCTUnwrap(target.split(separator: "#").last.map(String.init))
            XCTAssertEqual(MediaTimeFragment(fragment: fragment)?.seconds, 83, target)
            XCTAssertEqual(WikiLinkResolver.pathPart(target).removingPercentEncoding, "My Talk.m4a")
        }
    }

    func testRecognizedWordsAreNotReadAsMarkdown() {
        XCTAssertEqual(RecordingTranscriptNote.escaped("2 * 3 costs $5 [sic] a_b `x` <b> ~~no~~ \\"),
                       #"2 \* 3 costs \$5 \[sic\] a\_b \`x\` \<b> \~\~no\~\~ \\"#)
        XCTAssertEqual(RecordingTranscriptNote.escaped("a == b %% c"), #"a \== b \%% c"#)
        XCTAssertEqual(RecordingTranscriptNote.escaped("a = b, 5% off"), "a = b, 5% off")
        XCTAssertEqual(RecordingTranscriptNote.escaped("#budget and C# and # 1"), "\\#budget and C# and # 1")
        XCTAssertEqual(RecordingTranscriptNote.escaped("Ordinary words, said twice."), "Ordinary words, said twice.")
    }

    func testTheNameIsTheRecordingsWithAWordOfItsOwn() throws {
        XCTAssertEqual(RecordingTranscriptNote.stem(forRecording: try VaultPath("Audio/Dana Recording 2026-12-22 10-15.m4a")), "Dana Recording 2026-12-22 10-15 Transcript")
    }
}
