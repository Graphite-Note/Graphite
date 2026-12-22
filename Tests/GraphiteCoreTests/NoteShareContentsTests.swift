/**
 * File: NoteShareContentsTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Which files go with a shared note: its embeds through every level, each file once, loops ended, links left
 *              out and missing files named.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteShareContentsTests: XCTestCase {
    /// What `Trip.md` with `noteText` shares in a vault of `files`, whose links name whole vault paths.
    private func contents(ofNote noteText: String, files: [String: String] = [:]) async throws -> NoteShareContents {
        try await NoteShareContents.gathered(from: VaultPath("Trip.md"), noteText: noteText, text: { path in files[path.rawValue] },
                                             file: { link, _ in
                                                 let name = files.keys.contains(link.target) || link.target == "Trip.md" ? link.target : link.target + ".md"
                                                 return files.keys.contains(name) || name == "Trip.md" ? try? VaultPath(name) : nil
                                             })
    }

    private func paths(_ contents: NoteShareContents) -> [String] { contents.files.map(\.rawValue) }

    func testANotesEmbedsGoWithItAndItsLinksStay() async throws {
        let contents = try await contents(ofNote: """
        See [[Budget]] and ![[photo.png|300]], ![clip](clip.mov), ![[Plan.base#Table]] and ![[slides.pdf#page=3]].
        ![web](https://example.com/web.png) `![[code.png]]` %% ![[hidden.png]] %%
        """, files: ["Budget.md": "", "photo.png": "", "clip.mov": "", "Plan.base": "", "slides.pdf": "", "code.png": "", "hidden.png": ""])
        XCTAssertEqual(paths(contents), ["Trip.md", "photo.png", "clip.mov", "Plan.base", "slides.pdf"])
        XCTAssertEqual(contents.unresolvedTargets, [])
    }

    func testEmbeddedNotesAreFollowedThroughEveryLevelAndLoopsEnd() async throws {
        let contents = try await contents(ofNote: "![[Day one]] ![[photo.png]]", files: [
            "Day one.md": "![[Museum#Tickets]]", "Museum.md": "![[ticket.pdf]] ![[photo.png]] ![[Trip]] ![[Day one]]",
            "ticket.pdf": "", "photo.png": ""
        ])
        XCTAssertEqual(paths(contents), ["Trip.md", "Day one.md", "photo.png", "Museum.md", "ticket.pdf"])
    }

    func testAnEmbeddedCanvasBringsItsFileCards() async throws {
        let canvas = #"{"nodes":[{"id":"a","type":"file","file":"map 50%.png","x":0,"y":0,"width":10,"height":10}],"edges":[]}"#
        let contents = try await NoteShareContents.gathered(from: VaultPath("Trip.md"), noteText: "![[Board.canvas]]", text: { _ in canvas }, file: { link, _ in
            // A card's link starts with "/", the vault's root, as the index reads it.
            link.isWiki ? try? VaultPath(link.target) : link.target.removingPercentEncoding.flatMap { path in try? VaultPath(String(path.drop { $0 == "/" })) }
        })
        XCTAssertEqual(paths(contents), ["Trip.md", "Board.canvas", "map 50%.png"])
    }

    func testTheCoverAndThePictureIconGoWithTheNote() async throws {
        let contents = try await contents(ofNote: "---\nbanner: \"[[cover.jpg]]\"\nicon: \"[[clock.gif]]\"\nrelated: \"[[Budget]]\"\n---\nText",
                                          files: ["cover.jpg": "", "clock.gif": "", "Budget.md": ""])
        XCTAssertEqual(paths(contents), ["Trip.md", "cover.jpg", "clock.gif"])
    }

    func testAMissingFileIsNamedOnceAndTheRestIsKept() async throws {
        let contents = try await contents(ofNote: "![[gone.png]] ![[photo.png]] ![[Day one]]", files: ["photo.png": "", "Day one.md": "![[gone.png]]"])
        XCTAssertEqual(paths(contents), ["Trip.md", "photo.png", "Day one.md"])
        XCTAssertEqual(contents.unresolvedTargets, ["gone.png"])
    }

    func testANoteWithoutFilesOfTheVaultShowsNone() {
        XCTAssertEqual(NoteShareContents.shownFiles(inNoteText: "# Plan\n[[Budget]] ![web](https://example.com/a.png) ![[#Plan]]\n```\n![[a.png]]\n```"), [])
    }
}
