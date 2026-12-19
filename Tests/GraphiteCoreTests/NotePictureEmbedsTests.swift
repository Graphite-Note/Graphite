/**
 * File: NotePictureEmbedsTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The pictures of a note the phone's picture viewer swipes through, and the callouts that hide one.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 19/12/2026
 */

import XCTest
@testable import GraphiteCore

/// The viewer swipes through a note's pictures in reading order: block pictures, pictures in a
/// table, a callout, a list and a sentence, as written. Code, comments, web pictures and files
/// that are not pictures are not among them.
final class NotePictureEmbedsTests: XCTestCase {
    func testPicturesComeInReadingOrderFromBlocksTablesCalloutsAndSentences() {
        let text = """
        ---
        cover: "[[cover.png]]"
        ---
        # Trip

        ![[first.jpg]]

        | Day | Picture |
        | --- | --- |
        | 1 | ![[second.png\\|120]] |

        > [!note] Folded
        > ![[third.webp]]

        - A list ![[fourth.heic|200]] and a [[Note]] link.

        Text with ![alt](attachments/fifth%20photo.png) inside.
        """
        let pictures = NotePictureEmbeds.pictures(inNoteText: text)
        XCTAssertEqual(pictures.map(\.target), ["first.jpg", "second.png", "third.webp", "fourth.heic", "attachments/fifth%20photo.png"])
        XCTAssertEqual(pictures.map(\.isWiki), [true, true, true, true, false])
        let source = text as NSString
        for picture in pictures {
            XCTAssertEqual(source.substring(with: NSRange(location: picture.location, length: 1)), "!", "Each picture's place is its embed's `!`")
        }
        XCTAssertEqual(pictures.map(\.location), pictures.map(\.location).sorted())
    }

    func testCodeCommentsWebPicturesAndOtherFilesAreLeftOut() {
        let text = """
        ```
        ![[in-code.png]]
        ```
        Inline `![[in-span.png]]` code, %% ![[commented.png]] %% and ![web](https://example.com/photo.png).
        ![[Report.pdf]] ![[Other note]] [[linked.png]] ![[kept.svg]]
        """
        XCTAssertEqual(NotePictureEmbeds.pictures(inNoteText: text).map(\.target), ["kept.svg"])
    }

    /// Asked 2026-12-09: a video full screen swipes to the note's other pictures and videos, in the note's order. A video
    /// the system cannot play (WebM), a web video and audio stay out.
    func testTheViewersMediaAreThePicturesAndTheVideosTheSystemPlaysInReadingOrder() {
        let text = """
        ![[first.png]]
        ![[Lecture.mp4]] and ![clip](attachments/second%20clip.mov)
        ![[old.webm]] ![[talk.m4a]] ![web](https://example.com/video.mp4)
        > ![[last.jpg]] ![[Recap.M4V]]
        """
        let media = NotePictureEmbeds.media(inNoteText: text)
        XCTAssertEqual(media.map(\.target), ["first.png", "Lecture.mp4", "attachments/second%20clip.mov", "last.jpg", "Recap.M4V"])
        XCTAssertEqual(media.map(\.isVideo), [false, true, true, false, true])
        XCTAssertEqual(NotePictureEmbeds.pictures(inNoteText: text).map(\.target), ["first.png", "last.jpg"], "Pictures alone leave the videos out.")
    }

    func testAHeadingAfterThePictureIsNotPartOfItsTarget() {
        XCTAssertEqual(NotePictureEmbeds.pictures(inNoteText: "![[plan.png#part]]").map(\.target), ["plan.png"])
    }

    func testAPictureEmbeddedTwiceIsSwipedPastOnce() {
        XCTAssertEqual(NotePictureEmbeds.distinctInOrder(["a.png", "b.png", "a.png", "c.png", "b.png"]), ["a.png", "b.png", "c.png"])
    }

    func testThePositionCountsFromOneAndIsHiddenForASinglePicture() {
        XCTAssertEqual(NotePictureEmbeds.positionText(index: 2, count: 7), "3 of 7")
        XCTAssertNil(NotePictureEmbeds.positionText(index: 0, count: 1))
        XCTAssertNil(NotePictureEmbeds.positionText(index: 7, count: 7))
    }
}

/// The collapsed callouts around a place are the ones to open so a picture inside them shows.
final class CollapsedCalloutKeysTests: XCTestCase {
    private let text = """
    > [!note]- Outer
    > Before
    > > [!tip]- Inner
    > > ![[deep.png]]

    > [!note]+ Open
    > ![[shown.png]]

    > [!note]- Outer
    > ![[second.png]]
    """

    private func location(of fragment: String) -> Int { (text as NSString).range(of: fragment).location }

    func testEveryCollapsedCalloutAroundAPlaceIsListedOutermostFirst() {
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: location(of: "![[deep.png]]"), in: text, calloutExpansion: [:], device: .ipad),
                       ["note|Outer", "tip|Inner"])
    }

    func testAnOpenCalloutAndOneTheReaderOpenedAreNotListed() {
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: location(of: "![[shown.png]]"), in: text, calloutExpansion: [:], device: .ipad), [])
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: location(of: "![[deep.png]]"), in: text, calloutExpansion: ["note|Outer": true], device: .ipad),
                       ["tip|Inner"])
    }

    func testACalloutLikeAnEarlierOneHasItsOwnKey() {
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: location(of: "![[second.png]]"), in: text, calloutExpansion: [:], device: .ipad),
                       ["note|Outer|1"])
    }

    func testAPlaceOutsideEveryCalloutListsNone() {
        XCTAssertEqual(ReadAloudFolding.collapsedCalloutKeys(hiding: 0, in: text, calloutExpansion: [:], device: .ipad), [])
    }
}
