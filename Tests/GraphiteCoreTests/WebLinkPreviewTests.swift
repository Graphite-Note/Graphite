/**
 * File: WebLinkPreviewTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: YouTube addresses become video cards, page titles are read from oEmbed and HTML, and a bare address's
 *              menu writes a titled link or a preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class WebLinkPreviewTests: XCTestCase {
    private func video(_ address: String) -> WebVideo? { URL(string: address).flatMap(WebVideo.init(address:)) }

    func testYouTubeVideosAndPlaylistsAreRecognized() {
        XCTAssertEqual(video("https://www.youtube.com/watch?v=dQw4w9WgXcQ")?.content, .video(identifier: "dQw4w9WgXcQ"))
        XCTAssertEqual(video("https://youtu.be/dQw4w9WgXcQ?t=42")?.content, .video(identifier: "dQw4w9WgXcQ"))
        XCTAssertEqual(video("https://m.youtube.com/shorts/abcdefGHIJK")?.content, .video(identifier: "abcdefGHIJK"))
        XCTAssertEqual(video("https://www.youtube.com/playlist?list=PL5Q2soXY2Zi9OtbGJyUVHp1Gp3c_0Dymh")?.content,
                       .playlist(identifier: "PL5Q2soXY2Zi9OtbGJyUVHp1Gp3c_0Dymh"), "The request's first playlist.")
        XCTAssertEqual(video("https://www.youtube.com/playlist?list=PLcQYzfBAwuFs")?.isPlaylist, true, "The request's second playlist.")
        XCTAssertNil(video("https://www.youtube.com/@SAFARI"), "A channel has no card.")
        XCTAssertNil(video("https://example.com/watch?v=dQw4w9WgXcQ"))
        XCTAssertNil(video("https://www.youtube.com/watch?v=<script>"))
    }

    func testAVideoHasAFixedThumbnailAndEveryAddressAnOEmbedRequest() throws {
        let watched = try XCTUnwrap(video("https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        XCTAssertEqual(watched.directThumbnail, URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"))
        let playlist = try XCTUnwrap(video("https://www.youtube.com/playlist?list=PLcQYzfBAwuFs"))
        XCTAssertNil(playlist.directThumbnail, "A playlist's picture comes from oEmbed.")
        let request = try XCTUnwrap(playlist.oEmbedRequest?.absoluteString)
        XCTAssertTrue(request.hasPrefix("https://www.youtube.com/oembed?url=https://www.youtube.com/playlist?list%3DPLcQYzfBAwuFs"), request)
    }

    func testAYouTubeEmbedOnItsLineIsABlockInBothRenderers() throws {
        let note = "Lectures\n\n![Computer Architecture](https://www.youtube.com/playlist?list=PLcQYzfBAwuFs)\n\n![](https://example.com/photo.png)\n"
        let livePreviewEmbeds = LivePreviewBlockScanner.blocks(in: note as NSString).compactMap { block -> EmbedReference? in
            if case .embed(let embed) = block.kind { return embed }
            return nil
        }
        XCTAssertEqual(livePreviewEmbeds.count, 1, "The web image stays Markdown; the video is a block.")
        let embed = try XCTUnwrap(livePreviewEmbeds.first)
        XCTAssertEqual(embed.label, "Computer Architecture")
        XCTAssertNotNil(WebVideo(embed: embed))
        let readingEmbeds = NotePreviewDocument.blocks(from: note).filter { block in
            if case .embed = block { return true }
            return false
        }
        XCTAssertEqual(readingEmbeds.count, 1)
    }

    func testAYouTubeCardsTitleIsItsWordsWithoutTheSize() throws {
        func title(_ line: String) throws -> String? { try XCTUnwrap(EmbedLocator.standaloneEmbed(onLine: line)).title }
        XCTAssertEqual(try title("![Lecture 3|560](https://youtu.be/dQw4w9WgXcQ)"), "Lecture 3")
        XCTAssertEqual(try title("![Week 1 | Caches|560x315](https://youtu.be/dQw4w9WgXcQ)"), "Week 1 | Caches")
        XCTAssertNil(try title("![560x315](https://youtu.be/dQw4w9WgXcQ)"), "The page's own title is shown.")
        XCTAssertNil(try title("![](https://youtu.be/dQw4w9WgXcQ)"))
        XCTAssertEqual(try title("![Week 1 | Caches](https://youtu.be/dQw4w9WgXcQ)"), "Week 1 | Caches", "Not a size.")
    }

    func testTitlesAreReadFromOEmbedAndFromPages() {
        let oEmbed = Data(#"{"title":"Computer Architecture - Fall 2026","thumbnail_url":"https://i.ytimg.com/vi/abc/hqdefault.jpg","type":"video"}"#.utf8)
        XCTAssertEqual(WebLinkDetails.fromOEmbed(oEmbed),
                       WebLinkDetails(title: "Computer Architecture - Fall 2026", thumbnail: URL(string: "https://i.ytimg.com/vi/abc/hqdefault.jpg")))
        XCTAssertNil(WebLinkDetails.fromOEmbed(Data("Not Found".utf8)))
        let page = """
        <html><head><title>projects_and_seminars:fall2026:modern_ssds [SAFARI Research Group]</title>
        <meta property="og:title" content="Modern SSDs &amp; Storage &#8211; Fall 2026"></head></html>
        """
        XCTAssertEqual(WebLinkDetails.fromHTML(page)?.title, "Modern SSDs & Storage – Fall 2026", "og:title first, its references read.")
        XCTAssertEqual(WebLinkDetails.fromHTML("<TITLE>\n  Plain   page\n</TITLE>")?.title, "Plain page")
        XCTAssertNil(WebLinkDetails.fromHTML("<html><body>No title</body></html>"))
        XCTAssertEqual(WebLinkDetails.fromHTML("<title>Syst&egrave;mes num&eacute;riques &ndash; EPFL &amp;lt;</title>")?.title,
                       "Systèmes numériques – EPFL &lt;", "Named references are read, each once.")
    }

    /// Use Page Title wrote `Syst\u{FFFD}mes` for a page that is not in UTF-8.
    func testATitleIsReadInTheCharacterSetOfItsPage() throws {
        let title = "Systèmes numériques"
        let latinPage = try XCTUnwrap("<html><head><title>\(title)</title></head></html>".data(using: .isoLatin1))
        XCTAssertEqual(WebLinkDetails.fromPage(latinPage, textEncodingName: "iso-8859-1")?.title, title)
        XCTAssertEqual(WebLinkDetails.fromPage(latinPage, textEncodingName: nil)?.title, title, "As a browser reads a page that states nothing.")
        let stated = "<head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=windows-1251\"><title>Лекция</title></head>"
        XCTAssertEqual(WebLinkDetails.fromPage(try XCTUnwrap(stated.data(using: .windowsCP1251)), textEncodingName: nil)?.title, "Лекция")
        let modernPage = Data("<title>\(title)</title>é".utf8)
        XCTAssertEqual(WebLinkDetails.fromPage(modernPage, textEncodingName: nil)?.title, title)
        XCTAssertEqual(WebLinkDetails.fromPage(modernPage.dropLast(), textEncodingName: "utf-8")?.title, title, "Reading stopped within a character.")
    }

    func testUsePageTitleWritesAMarkdownLinkInPlaceOfTheAddress() throws {
        let text = "Course page: https://safari.ethz.ch/projects_and_seminars/fall2026/doku.php?id=modern_ssds now" as NSString
        let address = try XCTUnwrap(WebLinkEditing.bareAddress(at: text.range(of: "safari").location, in: text))
        let edit = try XCTUnwrap(WebLinkEditing.titledLink(address, title: "Modern SSDs [Fall]", in: text))
        let edited = text.replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(edited, "Course page: [Modern SSDs \\[Fall\\]](https://safari.ethz.ch/projects_and_seminars/fall2026/doku.php?id=modern_ssds) now")
        XCTAssertEqual((edited as NSString).substring(to: edit.selectionAfter.location).hasSuffix(")"), true, "The cursor goes after the link.")
    }

    func testShowPreviewPutsTheEmbedOnALineOfItsOwn() throws {
        let alone = "- https://www.youtube.com/playlist?list=PLcQYzfBAwuFs\n" as NSString
        let aloneAddress = try XCTUnwrap(WebLinkEditing.bareAddress(at: 5, in: alone))
        let aloneEdit = try XCTUnwrap(WebLinkEditing.preview(aloneAddress, title: "Lectures", in: alone))
        XCTAssertEqual(alone.replacingCharacters(in: aloneEdit.range, with: aloneEdit.replacement),
                       "- ![Lectures](https://www.youtube.com/playlist?list=PLcQYzfBAwuFs)\n", "A list item's embed is a block already.")
        let inSentence = "Watch https://youtu.be/dQw4w9WgXcQ tonight" as NSString
        let address = try XCTUnwrap(WebLinkEditing.bareAddress(at: 8, in: inSentence))
        let edit = try XCTUnwrap(WebLinkEditing.preview(address, title: "", in: inSentence))
        XCTAssertEqual(inSentence.replacingCharacters(in: edit.range, with: edit.replacement), "Watch \n![](https://youtu.be/dQw4w9WgXcQ)\n tonight")
    }

    func testShowPreviewKeepsACalloutAndATableWhole() throws {
        let callout = "> [!note] Films\n> https://youtu.be/dQw4w9WgXcQ\n> after" as NSString
        let addressInCallout = try XCTUnwrap(WebLinkEditing.bareAddress(at: callout.range(of: "youtu").location, in: callout))
        let calloutEdit = try XCTUnwrap(WebLinkEditing.preview(addressInCallout, title: "Film", in: callout))
        XCTAssertEqual(callout.replacingCharacters(in: calloutEdit.range, with: calloutEdit.replacement),
                       "> [!note] Films\n> ![Film](https://youtu.be/dQw4w9WgXcQ)\n> after", "Alone after the callout's marker, it is a block already.")
        let quotedSentence = "> Watch https://youtu.be/dQw4w9WgXcQ tonight" as NSString
        let quotedAddress = try XCTUnwrap(WebLinkEditing.bareAddress(at: quotedSentence.range(of: "youtu").location, in: quotedSentence))
        let quotedEdit = try XCTUnwrap(WebLinkEditing.preview(quotedAddress, title: "", in: quotedSentence))
        let edited = quotedSentence.replacingCharacters(in: quotedEdit.range, with: quotedEdit.replacement) as NSString
        XCTAssertEqual(edited, "> Watch \n> ![](https://youtu.be/dQw4w9WgXcQ)\n>  tonight", "Each new line stays in the quote.")
        XCTAssertTrue(edited.substring(to: quotedEdit.selectionAfter.location).hasSuffix("Q)"), "The cursor goes after the embed.")
        let table = "| Film | Year |\n| --- | --- |\n| https://youtu.be/dQw4w9WgXcQ | 2026 |" as NSString
        let addressInTable = try XCTUnwrap(WebLinkEditing.bareAddress(at: table.range(of: "youtu").location, in: table))
        XCTAssertFalse(WebLinkEditing.offersPreview(of: addressInTable, in: table), "A line of its own would cut the row in two.")
        XCTAssertNil(WebLinkEditing.preview(addressInTable, title: "Film", in: table))
        XCTAssertTrue(WebLinkEditing.offersPreview(of: quotedAddress, in: quotedSentence))
    }

    /// HUNT-791: a row was known only by the pipe at its start.
    func testShowPreviewIsNotOfferedInATableWithoutOuterPipes() throws {
        let address = "https://youtu.be/dQw4w9WgXcQ"
        func offersPreview(in note: String) throws -> Bool {
            let text = note as NSString
            let bareAddress = try XCTUnwrap(WebLinkEditing.bareAddress(at: text.range(of: "youtu").location, in: text), note)
            let isOffered = WebLinkEditing.offersPreview(of: bareAddress, in: text)
            XCTAssertEqual(WebLinkEditing.preview(bareAddress, title: "Film", in: text) != nil, isOffered, note)
            return isOffered
        }
        for table in ["Film | Year\n--- | ---\nOther | 2025\n\(address) | 2026", "\(address) | 2026\n--- | ---\n",
                      "Year | Film\r\n--- | ---\r\n2026 | \(address)\r\n",
                      "> [!note] Films\n> Film | Year\n> --- | ---\n> \(address) | 2026", "- Films\n  Film | Year\n  --- | ---\n  \(address) | 2026",
                      "- | \(address) | 2026 |\n  | --- | --- |"] {
            XCTAssertFalse(try offersPreview(in: table), table)
        }
        for sentence in ["Watch \(address) | tonight", "Film | Year\n--- | ---\n1 | 2\n\n\(address) | 2026", "a | b\n\(address) | 2026",
                         "Film | Year\n--- | ---\n1 | 2\n\(address)", "| Film | Year |\n| --- | --- |\n\(address) | 2026"] {
            XCTAssertTrue(try offersPreview(in: sentence), sentence)
        }
    }

    func testNoEditWhenTheAddressChangedOrIsNotBare() throws {
        let text = "See https://example.com/a here" as NSString
        let address = try XCTUnwrap(WebLinkEditing.bareAddress(at: 6, in: text))
        XCTAssertNil(WebLinkEditing.titledLink(address, title: "A", in: "See https://example.com/b here"), "The note changed since the menu opened.")
        XCTAssertNil(WebLinkEditing.bareAddress(at: 3, in: "[x](https://example.com)"), "A link's address is not bare.")
        XCTAssertNil(WebLinkEditing.bareAddress(at: 8, in: "`https://example.com`"), "Nor is one in code.")
    }
}
