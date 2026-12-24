/**
 * File: UiReadingViewTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The reading view's build and drawing of a note: properties, links, embeds, tasks, math and the rest.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 24/12/2026
 */

import XCTest
import AppKit
import AVFoundation
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
@testable import Textual
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class UiReadingViewTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "ReadingVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathComponent(".index.sqlite"))
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault)
    }

    private func write(_ text: String, to path: String) throws {
        let location = vault.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: location)
    }

    private func build(_ source: String, note: String) async throws -> ReadingViewBuild {
        try await ReadingViewBuilder().build(source: source, note: try VaultPath(note), root: vault, index: index, configuration: ReadingConfiguration())
    }

    /// The Markdown text of every block, callout and embedded note bodies included.
    private func markdownTexts(_ blocks: [RenderedBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .markdown(_, let text), .displayMath(_, let text), .heading(_, _, let text, _): [text]
            case .callout(_, _, let title, _, let body): [title] + markdownTexts(body)
            case .transclusion(_, _, _, let body): markdownTexts(body)
            default: []
            }
        }
    }

    /// The links of rendered text, in order, with their text.
    private func links(in markdown: String) throws -> [(text: String, location: URL)] {
        let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: markdown)
        return attributed.runs.compactMap { run in run.link.map { location in (String(attributed[run.range].characters), location) } }
    }

    /// What following a rendered link does: the target and whether it is a Wikilink, or the
    /// heading scrolled to.
    private func follow(_ location: URL) -> (navigated: [(target: String, isWiki: Bool)], scrolled: [String]) {
        var navigated: [(target: String, isWiki: Bool)] = []
        var scrolled: [String] = []
        let action = ObsidianMarkdownText.linkAction(root: vault, navigate: { target, isWiki in navigated.append((target, isWiki)) },
                                                     scrollToHeading: { anchor in scrolled.append(anchor) })
        action(location)
        return (navigated, scrolled)
    }

    // MARK: Markdown links (F190, F297)

    func testMarkdownLinksAreFollowedFromTheNotesOwnFolder() async throws {
        let source = "[Syllabus](../Syllabus.md) and [see](#Some%20Heading) and [slides](Lecture.pdf#page=12) and [web](https://example.com/page)\n"
        let build = try await build(source, note: "Course/Week 1/Notes.md")
        let renderedLinks = try links(in: markdownTexts(build.blocks).joined(separator: "\n"))
        XCTAssertEqual(renderedLinks.map(\.text), ["Syllabus", "see", "slides", "web"])

        let syllabus = follow(renderedLinks[0].location)
        XCTAssertEqual(syllabus.navigated.map(\.target), ["../Syllabus.md"])
        XCTAssertEqual(syllabus.navigated.map(\.isWiki), [false])
        XCTAssertEqual(WikiLinkResolver.directCandidates(target: "../Syllabus.md", source: try VaultPath("Course/Week 1/Notes.md"), isWiki: false).first?.rawValue,
                       "Course/Syllabus.md")

        let heading = follow(renderedLinks[1].location)
        XCTAssertTrue(heading.navigated.isEmpty)
        XCTAssertEqual(heading.scrolled, [NotePreviewDocument.anchor(forHeading: "Some Heading")])

        let slides = follow(renderedLinks[2].location)
        XCTAssertEqual(slides.navigated.map(\.target), ["Lecture.pdf#page=12"])

        XCTAssertEqual(renderedLinks[3].location.absoluteString, "https://example.com/page")
    }

    func testMarkdownLinkInAnEmbeddedNoteIsFollowedFromThatNote() async throws {
        try write("[Other](../Other.md) and [[#Summary]] and [top](#Summary) and [sharp](C%23%20notes.md#Part%20Two)\n\n# Summary\n", to: "Sub/Embedded.md")
        let host = try VaultPath("Notes/Host.md")
        let build = try await build("![[Sub/Embedded]]\n", note: host.rawValue)
        let renderedLinks = try links(in: markdownTexts(build.blocks).joined(separator: "\n"))
        let targets = renderedLinks.flatMap { link in follow(link.location).navigated }
        XCTAssertEqual(targets.map(\.target), ["../Other.md", "../Sub/Embedded.md#Summary", "../Sub/Embedded.md#Summary", "../Sub/C%23%20notes.md#Part Two"])
        XCTAssertEqual(targets.map(\.isWiki), [false, false, false, false])
        // Following resolves each target from the host note to exactly the file the embedded note names.
        let resolvedPaths = targets.map { target in WikiLinkResolver.directCandidates(target: target.target, source: host, isWiki: target.isWiki).first?.rawValue }
        XCTAssertEqual(resolvedPaths, ["Other.md", "Sub/Embedded.md", "Sub/Embedded.md", "Sub/C# notes.md"])
    }

    /// The embedded note's `[^1]` stayed as written and its definition stood in it as a paragraph.
    func testAnEmbeddedNotesFootnotesAreListedUnderItAndLinkedApartFromTheNotesOwn() async throws {
        try write("## Results\nMeasured twice[^1].\n\n## Notes\n[^1]: In the lab.\n", to: "Study.md")
        for embed in ["![[Study]]", "![[Study#Results]]"] {
            let build = try await build("Own claim[^1].\n\n\(embed)\n\n[^1]: Own source.\n", note: "Essay.md")
            let embedded = try XCTUnwrap(build.blocks.compactMap { block -> [RenderedBlock]? in
                if case .transclusion(_, _, _, let body) = block { body } else { nil }
            }.first, embed)
            guard case .footnotes(_, let notes)? = embedded.last else { return XCTFail("\(embed) lists the footnotes it refers to") }
            XCTAssertEqual(notes.map(\.number), [1], embed)
            XCTAssertEqual(notes.map { footnote in footnote.text.trimmingCharacters(in: .whitespaces) }, ["In the lab."], embed)
            XCTAssertFalse(markdownTexts(embedded).joined().contains("[^1]"), embed)
            guard case .footnotes(_, let ownNotes)? = build.blocks.last else { return XCTFail("The note's own footnotes") }
            XCTAssertEqual(ownNotes.map { footnote in footnote.text.trimmingCharacters(in: .whitespaces) }, ["Own source."], embed)
            // Each reference goes to the footnote of its own note.
            let referencingText = try XCTUnwrap(markdownTexts(embedded).first { text in text.contains("Measured twice") }, embed)
            let location = try XCTUnwrap(links(in: referencingText).first, embed).location
            XCTAssertEqual(follow(location).scrolled, notes.map { footnote in RenderedFootnote.anchor(for: footnote.linkNumber) }, embed)
            XCTAssertNotEqual(notes.map(\.linkNumber), ownNotes.map(\.linkNumber), embed)
        }
    }

    func testDestinationIsFoundAfterTheLabelAndBeforeTheTitle() async throws {
        let build = try await build("[Plan.md](Plan.md \"Plan.md\") and [see (Plan.md)](<Plan.md>)\n", note: "Folder/Note.md")
        let renderedLinks = try links(in: markdownTexts(build.blocks).joined(separator: "\n"))
        XCTAssertEqual(renderedLinks.map(\.text), ["Plan.md", "see (Plan.md)"])
        XCTAssertEqual(renderedLinks.compactMap { link in GraphiteOpenLink.target(of: link.location)?.target }, ["Plan.md", "Plan.md"])
        XCTAssertEqual(renderedLinks.compactMap { link in GraphiteOpenLink.target(of: link.location)?.isWiki }, [false, false])
    }

    func testFileLinkToAMissingNoteUnderTheVaultIsFollowed() throws {
        let missing = vault.appendingPathComponent("Folder/Missing.md")
        let result = follow(missing)
        XCTAssertEqual(result.navigated.map(\.target), ["Folder/Missing.md"])
    }

    // MARK: Frontmatter-like blocks (F192)

    func testBlockStartingWithARuleKeepsItsWikilinks() async throws {
        let build = try await build("# Section\n---\nSee [[Other Note]] for details.\n---\nMore text [[Third]]\n", note: "Note.md")
        let renderedLinks = try links(in: markdownTexts(build.blocks).joined(separator: "\n"))
        XCTAssertEqual(renderedLinks.map(\.text), ["Other Note", "Third"])
        XCTAssertEqual(renderedLinks.compactMap { link in GraphiteOpenLink.target(of: link.location)?.target }, ["Other Note", "Third"])
    }

    // MARK: Destinations and labels (F191, F708)

    func testTargetWithAnUnbalancedParenthesisStaysWhole() async throws {
        let build = try await build("See [[1) Introduction]] here\n", note: "Note.md")
        let text = markdownTexts(build.blocks).joined()
        let renderedLinks = try links(in: text)
        XCTAssertEqual(renderedLinks.map(\.text), ["1) Introduction"])
        XCTAssertEqual(renderedLinks.first.flatMap { link in GraphiteOpenLink.target(of: link.location)?.target }, "1) Introduction")
    }

    func testLabelEndingInABackslashStaysALink() async throws {
        let build = try await build("See [[Notes\\]] here\n", note: "Note.md")
        let renderedLinks = try links(in: markdownTexts(build.blocks).joined())
        XCTAssertEqual(renderedLinks.map(\.text), ["Notes\\"])
        XCTAssertEqual(renderedLinks.first.flatMap { link in GraphiteOpenLink.target(of: link.location)?.target }, "Notes\\")
    }

    /// `[[__init__ notes]]` was a bold "init" without its underscores.
    func testAWikilinkShowsItsNameAndAliasAsWritten() async throws {
        let source = "[[__init__ notes]] and [[Plan|a *b* ~~d~~ ==e== R&D x < y]] and [[IMG_3599_b]]\n"
        let build = try await build(source, note: "Note.md")
        let expectedLabels = ["__init__ notes", "a *b* ~~d~~ ==e== R&D x < y", "IMG_3599_b"]
        XCTAssertEqual(try links(in: markdownTexts(build.blocks).joined()).map(\.text), expectedLabels)
        XCTAssertEqual(try links(in: LivePreviewText.prepared(source, colorsEnabled: false, paletteHexByName: [:])).map(\.text), expectedLabels, "In a drawn block")
    }

    /// Two dollars in links, or two escaped ones, were read as the ends of a formula, which broke the links.
    func testDollarsInLinksAndEscapedDollarsAreText() async throws {
        let source = "[[US$]] and [[Plan|costs $5$ now]] and [a](https://example.com/$y), \\$HOME/bin:\\$PATH\n"
        let build = try await build(source, note: "Note.md")
        let markdown = markdownTexts(build.blocks).joined()
        XCTAssertEqual(try links(in: markdown).map(\.text), ["US$", "costs $5$ now", "a"])
        XCTAssertEqual(try links(in: markdown).last?.location.absoluteString, "https://example.com/$y")
        let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: markdown)
        XCTAssertTrue(String(attributed.characters).contains("$HOME/bin:$PATH"))
    }

    /// A table of contents showed the source of its headings' formulas, `($\mathbb{N}$)`, in Reading and in drawn blocks.
    func testALinkToAHeadingDrawsTheHeadingsFormulas() async throws {
        func drawnFormulas(in markdown: String) throws -> [(latex: String, target: String?)] {
            let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: markdown)
            // A formula a line may break in is drawn in pieces, of which the first has the whole formula's text.
            return attributed.runs.compactMap { run in
                guard let attachment = run.textual.attachment, !attachment.continuesFormula else { return nil }
                return (attachment.description, run.link.flatMap(GraphiteOpenLink.target(of:))?.target)
            }
        }
        let heading = #"0.2 Nombres ($\mathbb{N}$, $a_1*b_2$) & *co*"#
        let interval = "Intervalle $[0,1[$ et $x$"
        let source = "- [[#\(heading)]]\n- [[Sets#\(interval)]]\n"
        let build = try await build(source + "\n# \(heading)\nText\n", note: "Note.md")
        let inReading = markdownTexts(build.blocks).first ?? ""
        let inDrawnBlock = LivePreviewText.prepared(source, colorsEnabled: false, paletteHexByName: [:])
        for markdown in [inReading, inDrawnBlock] {
            let formulas = try drawnFormulas(in: markdown)
            XCTAssertEqual(formulas.map(\.latex), [#"$\mathbb{N}$"#, "$a_1*b_2$", "$[0,1[$", "$x$"], markdown)
            XCTAssertEqual(formulas.map(\.target), ["#" + heading, "#" + heading, "Sets#" + interval, "Sets#" + interval], "Each follows its link.")
            let text = String(try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: markdown).characters)
            XCTAssertTrue(text.contains("& *co*"), "The rest of the heading is shown as written: " + text)
            XCTAssertTrue(text.contains("Sets > Intervalle"), text)
        }
        XCTAssertTrue(build.blocks.contains { block in
            if case .heading(_, _, _, NotePreviewDocument.anchor(forHeading: heading)) = block { return true }
            return false
        }, "The link's target is the heading's anchor.")
        let asWritten = LivePreviewText.prepared("[[Cost $x$]], [[#A|costs $5$ now]] and [[#From $5 to $6]]", colorsEnabled: false, paletteHexByName: [:])
        XCTAssertEqual(try links(in: asWritten).map(\.text), ["Cost $x$", "costs $5$ now", "From $5 to $6"])
    }

    /// The Markdown parser drops the styles inside a link's text.
    func testAMarkdownLinksTextKeepsItsStyles() async throws {
        let build = try await build("See [**Bold** and *it*, ~~old~~ `sort(*)` text](https://example.com/a_b_c) and `[a *b*](c)`\n", note: "Note.md")
        let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: markdownTexts(build.blocks).joined())
        func text(with intent: InlinePresentationIntent) -> [String] {
            attributed.runs.filter { run in run.link != nil && run.inlinePresentationIntent?.contains(intent) == true }
                .map { run in String(attributed[run.range].characters) }
        }
        XCTAssertEqual(text(with: .stronglyEmphasized), ["Bold"])
        XCTAssertEqual(text(with: .emphasized), ["it"])
        XCTAssertEqual(text(with: .strikethrough), ["old"])
        XCTAssertEqual(text(with: .code), ["sort(*)"])
        XCTAssertEqual(String(attributed.characters), "See Bold and it, old sort(*) text and [a *b*](c)")
    }

    func testImageNameWithAnUnbalancedParenthesisKeepsItsWholeLocation() async throws {
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: vault.appendingPathComponent("Scan 2) final.png"))
        let build = try await build("Figure ![[Scan 2) final.png]] inline\n", note: "Note.md")
        let text = markdownTexts(build.blocks).joined()
        let attributed = try AttributedString(markdown: text)
        let imageLocations = attributed.runs.compactMap(\.imageURL)
        XCTAssertEqual(imageLocations.map(\.lastPathComponent), ["Scan 2) final.png"])
        XCTAssertFalse(String(attributed.characters).contains("final.png"))
    }

    // MARK: Zooming into an image inside text

    /// An image of the vault inside text (a sentence, a table cell) is drawn by the text, where
    /// only links take a tap or a click, so it carries a link that zooms into it, as Obsidian
    /// zooms; following that link zooms and navigates nowhere. An image that is already a
    /// link's text keeps its own link, and a web image gets none.
    func testAnImageInsideTextIsALinkThatZoomsIntoIt() async throws {
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: vault.appendingPathComponent("Scan 2) final.png"))
        let build = try await build("| Figure |\n| --- |\n| ![[Scan 2) final.png]] |\n", note: "Note.md")
        let text = markdownTexts(build.blocks).joined(separator: "\n")
        let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: text)
        let imageRuns = attributed.runs.filter { run in run.imageURL != nil }
        XCTAssertEqual(imageRuns.count, 1, text)
        let zoomLink = try XCTUnwrap(imageRuns.first?.link, text)
        XCTAssertEqual(GraphiteOpenLink.zoomedImagePath(of: zoomLink), try VaultPath("Scan 2) final.png"))

        var zoomedPaths: [VaultPath] = []
        var navigatedTargets: [String] = []
        let action = ObsidianMarkdownText.linkAction(root: vault, navigate: { target, _ in navigatedTargets.append(target) }, scrollToHeading: nil,
                                                     zoomImage: { path in zoomedPaths.append(path) })
        action(zoomLink)
        XCTAssertEqual(zoomedPaths, [try VaultPath("Scan 2) final.png")])
        XCTAssertEqual(navigatedTargets, [], "A zoom opens no file.")

        let web = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: "A ![chart](https://example.com/chart.png) here")
        XCTAssertEqual(web.runs.compactMap(\.link), [], "An image from the web is not the vault's to zoom.")
    }

    // MARK: Task markers (F189)

    func testLongTaskListIsRenderedInLinearTime() throws {
        let taskCount = 3000
        let lines = (0..<taskCount).map { number in number % 2 == 0 ? "- [x] done \(number)" : "- [ ] open \(number)" }
        let markdown = ObsidianInlineMarkup.preparedForReading(lines.joined(separator: "\n"), colorsEnabled: true, paletteHexByName: [:])
        let start = Date()
        let attributed = try ObsidianMarkdownParser(baseURL: nil, textSize: 17).attributedString(for: markdown)
        // Replacing the markers one search at a time took about 40 seconds for this list.
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)

        let tasks = attributed.runs.compactMap { run in run[ReadingTaskAttribute.self] }
        XCTAssertEqual(tasks.count, taskCount)
        XCTAssertEqual(tasks.filter(\.isChecked).count, taskCount / 2)
        XCTAssertFalse(String(attributed.characters).contains(ReadingMarkers.checkedTaskMarker))
        let struckText = attributed.runs.filter { run in run.strikethroughStyle != nil }.map { run in String(attributed[run.range].characters) }.joined()
        XCTAssertTrue(struckText.contains("done 0"))
        XCTAssertFalse(struckText.contains("open 1"))
    }

    func testCompletedTaskTextIsStruckThroughAfterItsCheckbox() throws {
        let markdown = ObsidianInlineMarkup.preparedForReading("- [x] done\n- [ ] open\n  - [x] nested", colorsEnabled: true, paletteHexByName: [:])
        let attributed = try ObsidianMarkdownParser(baseURL: nil, textSize: 17).attributedString(for: markdown)
        let struckRuns = attributed.runs.filter { run in run.strikethroughStyle != nil }.map { run in String(attributed[run.range].characters) }
        XCTAssertEqual(struckRuns.joined(separator: "|"), "done|nested")
        let checkboxRuns = attributed.runs.filter { run in run[AttributeScopes.TextualAttributes.AttachmentAttribute.self] != nil }
        XCTAssertEqual(checkboxRuns.count, 3)
        XCTAssertTrue(checkboxRuns.allSatisfy { run in run.strikethroughStyle == nil })
    }

    // MARK: Tags

    /// A tag's colour is part of the parsed text, which was kept when the accent changed.
    func testATagOnScreenFollowsTheAccent() async throws {
        func text(accent: Color) -> AnyView {
            AnyView(ObsidianMarkdownText(markdown: "#exam #lecture", root: vault, textSize: 40, navigate: { _, _ in }, scrollToHeading: { _ in })
                .environment(\.accent, accent).environment(\.colorScheme, .light).frame(width: 400, height: 100))
        }
        let hosting = NSHostingView(rootView: text(accent: Color(red: 1, green: 0, blue: 0)))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        defer { window.contentView = nil; window.orderOut(nil) }
        /// How many pixels of the tags are clearly red, and how many clearly blue.
        func drawnColors() -> (red: Int, blue: Int) {
            hosting.layoutSubtreeIfNeeded()
            guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return (0, 0) }
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            var counts = (red: 0, blue: 0)
            for row in 0..<bitmap.pixelsHigh {
                for column in 0..<bitmap.pixelsWide {
                    guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.5 else { continue }
                    if color.redComponent > color.blueComponent + 0.4 { counts.red += 1 }
                    if color.blueComponent > color.redComponent + 0.4 { counts.blue += 1 }
                }
            }
            return counts
        }
        try await waitUntil("red tags") { drawnColors().red > 50 }
        hosting.rootView = text(accent: Color(red: 0, green: 0, blue: 1))
        try await waitUntil("blue tags") { drawnColors().blue > 50 }
        XCTAssertEqual(drawnColors().red, 0)
    }

    // MARK: Private-use characters (F538)

    func testPrivateUseCharactersInTheNoteAreKept() async throws {
        let build = try await build("Icon \u{E005} and glyph \u{E000}X \u{E007}\u{E010} here\n- [ ] task\n", note: "Note.md")
        let text = markdownTexts(build.blocks).joined()
        let attributed = try ObsidianMarkdownParser(baseURL: nil, textSize: 17).attributedString(for: text)
        XCTAssertTrue(String(attributed.characters).contains("Icon \u{E005} and glyph \u{E000}X \u{E007}\u{E010} here"))
        let checkboxes = attributed.runs.compactMap { run in run[AttributeScopes.TextualAttributes.AttachmentAttribute.self] }
        XCTAssertEqual(checkboxes.count, 1)
    }

    /// BUG-MDCORE-06: Live Preview's rendered blocks showed a note's private-use characters as U+FFFD.
    func testPrivateUseCharactersInLivePreviewBlocksAreKept() throws {
        let written = "Icon \u{E005} and glyph \u{E000}X \u{E00A}here"
        let prepared = LivePreviewText.prepared(written + " and [[Note]]", colorsEnabled: true, paletteHexByName: [:])
        let shown = String(try ObsidianMarkdownParser(baseURL: nil, textSize: 17).attributedString(for: prepared).characters)
        XCTAssertTrue(shown.contains(written), shown)
        XCTAssertFalse(shown.contains("\u{FFFD}"), shown)
    }

    // MARK: Wikilink labels shared with Live Preview

    /// BUG-READING-05: Live Preview labelled `[[Note#Heading]]` as written, reading view as "Note > Heading".
    func testLivePreviewBlocksLabelWikilinksAsReadingViewDoes() async throws {
        let source = "[[Lecture 3#Proof]], [[Note.md]], [[Note#^block]], [[#Local]] and [[Other|alias]]\n"
        let readingLabels = try links(in: markdownTexts(try await build(source, note: "Host.md").blocks).joined()).map(\.text)
        let livePreviewLabels = try links(in: LivePreviewText.prepared(source, colorsEnabled: false, paletteHexByName: [:])).map(\.text)
        XCTAssertEqual(readingLabels, ["Lecture 3 > Proof", "Note", "Note > block", "Local", "alias"])
        XCTAssertEqual(livePreviewLabels, readingLabels)
    }

    // MARK: Embedded notes (F537, F542, F543)

    func testEmbeddedNoteTooLargeIsShownAsALink() async throws {
        try write(String(repeating: "x", count: NotePreviewDocument.maximumEmbeddedNoteBytes + 1), to: "Big Log.md")
        let build = try await build("![[Big Log]]\n", note: "Note.md")
        XCTAssertFalse(MarkdownPreview.containsMissingEmbed(build.blocks))
        let renderedLinks = try links(in: markdownTexts(build.blocks).joined())
        XCTAssertEqual(renderedLinks.map(\.text), ["Big Log"])
        let target = try XCTUnwrap(renderedLinks.first.flatMap { link in GraphiteOpenLink.target(of: link.location) })
        XCTAssertEqual(target.target, "Big%20Log.md")
        XCTAssertFalse(target.isWiki)
    }

    func testUnresolvedInlineEmbedAsksForABuildOnceIndexed() async throws {
        let unresolved = try await build("- Figure: ![[plot.png]]\n", note: "Note.md")
        XCTAssertTrue(unresolved.hasUnresolvedEmbeds)
        let plain = try await build("- Figure: [[Other]]\n", note: "Note.md")
        XCTAssertFalse(plain.hasUnresolvedEmbeds)
    }

    func testTableOfContentsLinkScrollsToTheHeadingItsSlugNames() async throws {
        let build = try await build("1. [Overview](#1-overview)\n2. [Notes](#notes-1)\n\n## 1. Overview\nText\n\n## Notes\nA\n\n## Notes\nB\n\n## Footnote 1\nSee[^1]\n\n[^1]: Footnote\n", note: "Note.md")
        let overview = NotePreviewDocument.anchor(forHeading: "1. Overview")
        let notes = NotePreviewDocument.anchor(forHeading: "Notes")
        XCTAssertEqual(HeadingScrollRequest.readingScrollTarget(forLinkAnchor: "1-overview", in: build.blocks), overview)
        XCTAssertEqual(HeadingScrollRequest.readingScrollTarget(forLinkAnchor: "notes-1", in: build.blocks),
                       HeadingScrollRequest.readingScrollTarget(anchor: notes, occurrence: 1))
        XCTAssertEqual(HeadingScrollRequest.readingScrollTarget(forLinkAnchor: notes, in: build.blocks), notes)
        XCTAssertEqual(HeadingScrollRequest.readingScrollTarget(forLinkAnchor: RenderedFootnote.anchor(for: 1), in: build.blocks), RenderedFootnote.anchor(for: 1))
        XCTAssertEqual(HeadingScrollRequest(anchor: "1-overview").readingScrollTarget(in: build.blocks), overview)
    }

    /// `[[Note#Chapter 2#Exercises]]` scrolls to the exercises of the second chapter.
    func testAHeadingPathScrollsToTheHeadingInsideItsParent() async throws {
        let build = try await build("# Chapter 1\n## Exercises\none\n# Chapter 2\n## Exercises\ntwo\n", note: "Note.md")
        let exercises = NotePreviewDocument.anchor(forHeading: "Exercises")

        XCTAssertEqual(HeadingScrollRequest(anchor: NotePreviewDocument.anchor(forHeading: "Chapter 2#Exercises")).readingScrollTarget(in: build.blocks),
                       HeadingScrollRequest.readingScrollTarget(anchor: exercises, occurrence: 1))
        XCTAssertEqual(HeadingScrollRequest.readingScrollTarget(forLinkAnchor: NotePreviewDocument.anchor(forHeading: "Chapter 1#Exercises"), in: build.blocks), exercises)
    }

    /// The lazy stack scrolls to a heading not built yet only by its row, so each scroll
    /// target names the top-level block it is in.
    func testEachScrollTargetNamesTheRowThatHoldsIt() async throws {
        let build = try await build("- [[#Results]]\n\n## Results\nText\n\n> [!note] Box\n> ## Inside\n> More\n\nSee[^1]\n\n[^1]: Footnote\n", note: "Note.md")
        func rowIdentifier(_ target: String) -> String? { HeadingScrollRequest.readingRowIdentifier(holding: target, in: build.blocks) }
        let resultsAnchor = NotePreviewDocument.anchor(forHeading: "Results")
        let results = try XCTUnwrap(build.blocks.first { block in
            if case .heading(_, _, _, resultsAnchor) = block { return true }
            return false
        })
        let callout = try XCTUnwrap(build.blocks.first { block in
            if case .callout = block { return true }
            return false
        })
        let footnotes = try XCTUnwrap(build.blocks.first { block in
            if case .footnotes = block { return true }
            return false
        })
        XCTAssertEqual(rowIdentifier(resultsAnchor), results.id)
        XCTAssertEqual(rowIdentifier(NotePreviewDocument.anchor(forHeading: "Inside")), callout.id)
        XCTAssertEqual(rowIdentifier(RenderedFootnote.anchor(for: 1)), footnotes.id)
        XCTAssertNil(rowIdentifier("missing"))
    }

    func testOnlyTheNotesFirstHeadingOfANameIsAScrollTarget() async throws {
        try write("## Summary\nEmbedded text\n", to: "Template.md")
        let build = try await build("![[Template]]\n\n## Summary\nFirst\n\n## Summary\nSecond\n", note: "Note.md")
        func anchors(_ blocks: [RenderedBlock]) -> [String?] {
            blocks.flatMap { block -> [String?] in
                switch block {
                case .heading(_, _, _, let anchor): [anchor]
                case .transclusion(_, _, _, let body), .callout(_, _, _, _, let body): anchors(body)
                default: []
                }
            }
        }
        // The repeated heading is a scroll target of its own, numbered as in the outline,
        // which a link to the heading never names.
        let anchor = NotePreviewDocument.anchor(forHeading: "Summary")
        XCTAssertEqual(anchors(build.blocks), [nil, anchor, HeadingScrollRequest.readingScrollTarget(anchor: anchor, occurrence: 1)])
        XCTAssertNotEqual(HeadingScrollRequest.readingScrollTarget(anchor: anchor, occurrence: 1), anchor)
    }

    // MARK: Media (F196)

    func testMediaPlayersOutliveRowsAndEndWithTheirEmbeds() throws {
        let players = ReadingMediaPlayers()
        let recording = vault.appendingPathComponent("Lecture.m4a")
        let clip = vault.appendingPathComponent("Clip.mp4")
        let recordingPlayback = players.playback(for: recording)
        XCTAssertTrue(players.playback(for: recording) === recordingPlayback)
        XCTAssertNil(players.existingPlayback(for: clip))
        _ = players.playback(for: clip)
        players.keepPlaybacks(for: [recording])
        XCTAssertTrue(players.existingPlayback(for: recording) === recordingPlayback)
        XCTAssertNil(players.existingPlayback(for: clip))

        // A row's own player is kept once it plays, and does not replace one the note keeps.
        let clipPlayback = EmbeddedMediaPlayback(location: clip)
        XCTAssertFalse(players.isKept(clipPlayback))
        players.keep(clipPlayback)
        XCTAssertTrue(players.isKept(clipPlayback))
        let otherRecordingPlayback = EmbeddedMediaPlayback(location: recording)
        players.keep(otherRecordingPlayback)
        XCTAssertFalse(players.isKept(otherRecordingPlayback))
        XCTAssertTrue(players.isKept(recordingPlayback))
    }

    func testMediaLocationsIncludeCalloutsAndEmbeddedNotes() throws {
        let recording = vault.appendingPathComponent("Lecture.m4a")
        let clip = vault.appendingPathComponent("Clip.mp4")
        let blocks: [RenderedBlock] = [
            .audio(id: 1, location: recording, name: "Lecture.m4a"),
            .callout(id: 2, type: "note", title: "Clip", folding: .notFoldable, body: [.video(id: 3, location: clip)]),
        ]
        XCTAssertEqual(MarkdownPreview.mediaLocations(in: blocks), [recording, clip])
    }

    // MARK: Markers next to combining marks (F539)

    func testHighlightStartingWithACombiningMarkIsApplied() throws {
        let markdown = ObsidianInlineMarkup.preparedForReading("==\u{0301}e accent== after", colorsEnabled: true, paletteHexByName: [:])
        let attributed = try ObsidianMarkdownParser(baseURL: nil, textSize: 17).attributedString(for: markdown)
        let scalarValues = attributed.unicodeScalars.map(\.value)
        XCTAssertFalse(scalarValues.contains(0xE003))
        XCTAssertFalse(scalarValues.contains(0xE004))
        let highlightedText = attributed.runs.filter { run in run[RoundedRunBackgroundAttribute.self] != nil }.map { run in String(attributed[run.range].characters) }.joined()
        XCTAssertEqual(highlightedText, "\u{0301}e accent")
        XCTAssertTrue(String(attributed.characters).hasSuffix(" after"))
    }

    // MARK: Build reuse (P11, P47)

    func testBuildKeyDescribesOnlyAnEqualBuild() throws {
        let path = try VaultPath("Note.md")
        let configuration = ReadingConfiguration()
        let key = ReadingBuildKey(source: "Text", path: path, root: vault, configuration: configuration, dependsOnIndex: false)
        XCTAssertTrue(key.describesBuild(of: "Text", path: path, root: vault, configuration: configuration))
        var laterIndex = configuration
        laterIndex.indexVersion += 1
        XCTAssertTrue(key.describesBuild(of: "Text", path: path, root: vault, configuration: laterIndex))
        var largerText = configuration
        largerText.textSize = 30
        XCTAssertTrue(key.describesBuild(of: "Text", path: path, root: vault, configuration: largerText))

        XCTAssertFalse(key.describesBuild(of: "Changed", path: path, root: vault, configuration: configuration))
        XCTAssertFalse(key.describesBuild(of: "Text", path: try VaultPath("Other.md"), root: vault, configuration: configuration))
        var savedDrawing = configuration
        savedDrawing.drawingVersion += 1
        XCTAssertFalse(key.describesBuild(of: "Text", path: path, root: vault, configuration: savedDrawing))
        var withoutColors = configuration
        withoutColors.colorsEnabled = false
        XCTAssertFalse(key.describesBuild(of: "Text", path: path, root: vault, configuration: withoutColors))

        let indexedKey = ReadingBuildKey(source: "Text", path: path, root: vault, configuration: configuration, dependsOnIndex: true)
        XCTAssertTrue(indexedKey.describesBuild(of: "Text", path: path, root: vault, configuration: configuration))
        XCTAssertFalse(indexedKey.describesBuild(of: "Text", path: path, root: vault, configuration: laterIndex))
    }

    func testFrontmatterBecomesPropertiesAndTheBodyKeepsItsLinks() async throws {
        let build = try await build("---\ntitle: Lecture\n---\n# Heading\n\nSee [[Other]] and **bold** text\n", note: "Note.md")
        guard case .properties(let properties, _) = build.blocks.first else { return XCTFail("The note's properties are not shown first.") }
        XCTAssertEqual(properties.map(\.key), ["title"])
        let texts = markdownTexts(build.blocks)
        XCTAssertFalse(texts.joined().contains("title: Lecture"))
        let renderedLinks = try links(in: texts.joined(separator: "\n"))
        XCTAssertEqual(renderedLinks.map(\.text), ["Other"])
        XCTAssertTrue(texts.contains { text in text.contains("**bold** text") })
    }

    // MARK: Thumbnails (F541, P23)

    private func writePNG(width: Int, height: Int, to location: URL) throws {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return XCTFail("Cannot make a test image.")
        }
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let imageData = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(imageData, UTType.png.identifier as CFString, 1, nil) else {
            return XCTFail("Cannot encode a test image.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try (imageData as Data).write(to: location)
    }

    func testThumbnailIsMadeAgainOnlyWhenItsFileChanges() async throws {
        let cache = ReadingImageCache()
        let location = vault.appendingPathComponent("Photo.png")
        try writePNG(width: 40, height: 20, to: location)
        // A whole second, which setting the date again below keeps exactly.
        let modificationDate = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: modificationDate], ofItemAtPath: location.path)
        XCTAssertNil(cache.lastThumbnail(for: location, kind: .block))
        let first = try await cache.thumbnail(for: location, kind: .block)
        XCTAssertEqual(first.aspectRatio, 2)
        // Decoded when loaded, so the embed draws these pixels without decoding them again.
        XCTAssertEqual(first.image.width, 40)
        XCTAssertEqual(first.image.height, 20)
        XCTAssertFalse(first.isEditableDrawing)
        XCTAssertTrue(cache.lastThumbnail(for: location, kind: .block)?.image === first.image)

        // Unreadable bytes of the same size and date: only the cached thumbnail can be shown.
        let attributes = try FileManager.default.attributesOfItem(atPath: location.path)
        let byteCount = try XCTUnwrap((attributes[.size] as? NSNumber)?.intValue)
        try Data(count: byteCount).write(to: location)
        try FileManager.default.setAttributes([.modificationDate: modificationDate], ofItemAtPath: location.path)
        let cached = try await cache.thumbnail(for: location, kind: .block)
        XCTAssertTrue(cached.image === first.image)

        // A new modification date means the file changed, so it is read again.
        try FileManager.default.setAttributes([.modificationDate: modificationDate.addingTimeInterval(5)], ofItemAtPath: location.path)
        do {
            _ = try await cache.thumbnail(for: location, kind: .block)
            XCTFail("A changed file was not read again.")
        } catch {}

        try writePNG(width: 30, height: 60, to: location)
        let replaced = try await cache.thumbnail(for: location, kind: .block)
        XCTAssertEqual(replaced.aspectRatio, 0.5)
    }

    func testInlineThumbnailIsDecodedWhenLoaded() async throws {
        let cache = ReadingImageCache()
        let location = vault.appendingPathComponent("Figure.png")
        try writePNG(width: 50, height: 25, to: location)
        let thumbnail = try await cache.thumbnail(for: location, kind: .inline)
        let image = thumbnail.image
        XCTAssertEqual(image.width, 50)
        XCTAssertEqual(image.height, 25)
        XCTAssertNil(cache.lastThumbnail(for: location, kind: .block))
    }

    // MARK: Images in tables

    /// Three images side by side, each nearly as wide as the note: they shrink until the
    /// table fits the note, as in Obsidian. They used to keep their full width, so the
    /// table was three notes wide and scrolled sideways.
    func testImagesInATableShrinkUntilTheTableFitsTheNote() async throws {
        let images = try ["a", "b", "c"].map { name in try imageMarkdown(named: name, width: 500, height: 250) }
        let table = "| One | Two | Six |\n| --- | --- | --- |\n| \(images.joined(separator: " | ")) |\n"
        let noteWidth: CGFloat = 600
        let cellFrames = try await tableCellFrames(ofMarkdown: table, noteWidth: noteWidth) { cellFrames in
            cellFrames.count == 6 && (cellFrames[.init(row: 1, column: 0)]?.height ?? 0) > 60
        }
        let imageCells = (0..<3).compactMap { column in cellFrames[.init(row: 1, column: column)] }
        XCTAssertEqual(imageCells.count, 3)
        XCTAssertLessThanOrEqual(imageCells.map(\.maxX).max() ?? .infinity, noteWidth, "the table ends inside the note")
        for imageCell in imageCells {
            // The columns share the note's width, less the gaps between them and the border.
            XCTAssertGreaterThan(imageCell.width, noteWidth / 3 - 10)
            XCTAssertLessThan(imageCell.width, noteWidth / 3)
            // An image is half as tall as it is wide; the cell adds its padding around it.
            XCTAssertEqual(imageCell.height, imageCell.width / 2, accuracy: 20)
        }
    }

    // MARK: Audio inside text

    /// `![[recording.mp3]]` in a table cell is a player in the cell, as in Obsidian, not a
    /// link to the file; the note keeps its player as it keeps a block's. On a line of its
    /// own it stays the block player.
    func testAudioEmbeddedInATableCellIsAPlayerInTheCell() async throws {
        try write("", to: "a1l1-hd-pron-ich.mp3")
        try write("", to: "Lecture.m4a")
        let source = "| Word | Swiss |\n| --- | --- |\n| ich | ![[a1l1-hd-pron-ich.mp3]] |\n\n![[Lecture.m4a]]\n"
        let readingBuild = try await build(source, note: "Pronunciation.md")
        XCTAssertEqual(readingBuild.inlineAudioLocations.map(\.lastPathComponent), ["a1l1-hd-pron-ich.mp3"])
        XCTAssertTrue(readingBuild.blocks.contains { block in
            if case .audio(_, let location, _) = block { location.lastPathComponent == "Lecture.m4a" } else { false }
        }, "an embed on a line of its own is the block player")
        let tableText = try XCTUnwrap(markdownTexts(readingBuild.blocks).first { text in text.contains("| Word |") })
        let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: tableText)
        XCTAssertEqual(attributed.runs.compactMap(\.imageURL).map(\.lastPathComponent), ["a1l1-hd-pron-ich.mp3"], "an attachment, not a link")
        XCTAssertTrue(attributed.runs.allSatisfy { run in run.link == nil }, "no link, not even a picture's zoom")

        // Laid out, the cell holds the player, as wide as Obsidian's; a link to the file was
        // about 140 points wide.
        let cellFrames = try await tableCellFrames(ofMarkdown: tableText, noteWidth: 700) { cellFrames in
            (cellFrames[.init(row: 1, column: 1)]?.width ?? 0) >= InlineAudioAttachment.naturalWidth
        }
        let playerCell = try XCTUnwrap(cellFrames[.init(row: 1, column: 1)])
        XCTAssertGreaterThanOrEqual(playerCell.width, InlineAudioAttachment.naturalWidth)
        XCTAssertGreaterThanOrEqual(playerCell.height, InlineAudioAttachment.height)
    }

    /// A click on the player's button in a table cell reaches the button through the text
    /// selection that covers the text: the note then keeps the player, as
    /// it keeps one that plays. The file is empty and tests mute players, so nothing is heard.
    func testAClickOnThePlayButtonOfAnAudioPlayerInATableCellReachesIt() async throws {
        let table = try hostedAudioTable(tableEditor: nil)
        defer { table.close() }
        try await table.click(at: table.playButtonPoint, until: { table.players.existingPlayback(for: table.recording) != nil })
        let playback = try XCTUnwrap(table.players.existingPlayback(for: table.recording), "the click reached the Play button")
        playback.player.pause()
    }

    /// With a link in the same cell, the link's tap target covers the cell's text, and leaves
    /// the player to its own clicks (Textual patch 40); the link still follows a click.
    func testAClickOnThePlayButtonOfAnAudioPlayerBesideALinkReachesIt() async throws {
        let table = try hostedAudioTable(tableEditor: nil, besideTheRecording: "[web](https://example.com/page)")
        defer { table.close() }
        try await table.click(at: table.playButtonPoint, until: { table.players.existingPlayback(for: table.recording) != nil })
        let playback = try XCTUnwrap(table.players.existingPlayback(for: table.recording), "the click reached the Play button")
        playback.player.pause()
    }

    /// In Live Preview a click on a table opens its cell for editing, except on the player,
    /// which the tap target leaves to the player.
    func testInLivePreviewAClickOnThePlayerPlaysAndAClickBesideItEditsTheCell() async throws {
        let editor = LivePreviewTableEditor()
        let table = try hostedAudioTable(tableEditor: editor)
        defer { table.close() }
        try await table.click(at: table.playButtonPoint, until: { table.players.existingPlayback(for: table.recording) != nil })
        XCTAssertNotNil(table.players.existingPlayback(for: table.recording), "the click reached the Play button")
        XCTAssertNil(editor.editingCell, "the click on the player edits no cell")
        table.players.existingPlayback(for: table.recording)?.player.pause()

        // Below the player, still in its cell.
        let besidePlayer = CGPoint(x: table.playButtonPoint.x, y: table.playerFrame.maxY + 4)
        try await table.click(at: besidePlayer, until: { editor.editingCell != nil })
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 1))
    }

    /// HUNT-439: a recording in a table cell played to its end turns its button back to Play, so one click plays it
    /// again; the button kept showing Pause, and the first click only turned it back. In reading view and in Live
    /// Preview's table. The clip has a picture track and no sound, and tests mute players, so nothing is heard.
    func testARecordingInATableCellPlayedToItsEndPlaysAgainWithOneClick() async throws {
        try await Self.writeOneSecondClipWithoutSound(to: vault.appendingPathComponent("du.m4a"))
        for tableEditor in [nil, LivePreviewTableEditor()] {
            let view = tableEditor == nil ? "reading view" : "Live Preview"
            let table = try hostedAudioTable(tableEditor: tableEditor, recordingName: "du.m4a")
            defer { table.close() }
            try await table.click(at: table.playButtonPoint, until: { (table.players.existingPlayback(for: table.recording)?.player.rate ?? 0) != 0 })
            let player = try XCTUnwrap(table.players.existingPlayback(for: table.recording)?.player, "\(view): Play started the recording")
            try await waitUntil("the recording played to its end in \(view)", timeoutSeconds: 10) {
                player.rate == 0 && player.currentTime().seconds >= 0.9
            }
            try await letButtonsHearThePlayer() // The button turns back to Play a moment after the player stops.
            try table.clickOnce(at: table.playButtonPoint)
            try await waitUntil("one click played the recording again in \(view)", timeoutSeconds: 3) { player.rate != 0 }
            player.pause()
        }
    }

    /// HUNT-446: a note's embeds of one recording share its player, so the button of each says what that player does,
    /// whichever embed started it. Both are open before either is played, each with a player of its own until then. One
    /// click on the other embed's button tells what it showed: Pause stops the recording, Play would start it.
    func testTwoEmbedsOfOneRecordingShowThatItPlaysWhicheverStartedIt() async throws {
        try await Self.writeOneSecondClipWithoutSound(to: vault.appendingPathComponent("du.m4a"))
        let table = try hostedAudioTable(tableEditor: nil, recordingName: "du.m4a", rowCount: 2)
        defer { table.close() }
        try await waitUntil("both players are laid out", timeoutSeconds: 5, pollingIntervalSeconds: 0.05) {
            table.hostingView.layoutSubtreeIfNeeded()
            return table.recorder.frames.count == 2
        }
        let firstButton = table.playButtonPoint(ofPlayer: 0), secondButton = table.playButtonPoint(ofPlayer: 1)
        try await table.click(at: firstButton, until: { (table.players.existingPlayback(for: table.recording)?.player.rate ?? 0) != 0 })
        let player = try XCTUnwrap(table.players.existingPlayback(for: table.recording)?.player, "Play started the recording")
        player.actionAtItemEnd = .none // The one-second clip goes on at its last frame, so only a click stops it.

        try await letButtonsHearThePlayer()
        try table.clickOnce(at: secondButton)
        try await waitUntil("the second embed pauses the recording the first one started", timeoutSeconds: 3) { player.rate == 0 }
        try await letButtonsHearThePlayer()
        try table.clickOnce(at: secondButton)
        try await waitUntil("the second embed plays the note's player again", timeoutSeconds: 3) { player.rate != 0 }
        // The first embed was told of this start by the player alone.
        try await letButtonsHearThePlayer()
        try table.clickOnce(at: firstButton)
        try await waitUntil("the first embed pauses what the second one started", timeoutSeconds: 3) { player.rate == 0 }
    }

    /// A few turns of the main queue, in which every embed's button follows its player: what a button shows is told here
    /// by what one click on it does, which must not be sent too early or twice.
    private func letButtonsHearThePlayer() async throws {
        var turnCount = 0
        try await waitUntil("the buttons follow the player") {
            turnCount += 1
            return turnCount > 10
        }
    }

    /// A clip of one second with a picture track and no sound track, in an MPEG-4 file AVFoundation plays as it plays
    /// a recording, whatever the file's name.
    private static func writeOneSecondClipWithoutSound(to location: URL) async throws {
        let writer = try AVAssetWriter(outputURL: location, fileType: .mp4)
        let pictureInput = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
                                                                                    AVVideoWidthKey: 16, AVVideoHeightKey: 16])
        let pictureAdaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: pictureInput, sourcePixelBufferAttributes: nil)
        writer.add(pictureInput)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frameIndex in 0..<10 {
            try await waitUntil("the writer takes a frame", timeoutSeconds: 5, pollingIntervalSeconds: 0.005) { pictureInput.isReadyForMoreMediaData }
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
            XCTAssertTrue(pictureAdaptor.append(try XCTUnwrap(pixelBuffer), withPresentationTime: CMTime(value: CMTimeValue(frameIndex), timescale: 10)))
        }
        pictureInput.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, String(describing: writer.error))
    }

    /// A table whose cell holds the player of `recordingName` (an empty file unless the test wrote one), in each of
    /// `rowCount` rows, hosted in a window that takes clicks.
    private func hostedAudioTable(tableEditor: LivePreviewTableEditor?, besideTheRecording text: String = "",
                                  recordingName: String = "du.mp3", rowCount: Int = 1) throws -> HostedAudioTable {
        let recording = vault.appendingPathComponent(recordingName)
        if !FileManager.default.fileExists(atPath: recording.path) { try write("", to: recordingName) }
        let row = "| du | ![\(recordingName)](\(GraphiteOpenLink.markdownDestination(recording))) \(text) |\n"
        let markdown = "| Word | Swiss |\n| --- | --- |\n" + String(repeating: row, count: rowCount)
        tableEditor?.update(source: markdown, textSize: 17,
                            sourceEditing: RenderedBlockSourceEditing(replaceSource: { _, _ in }, setIsEditingInView: { _, _ in }))
        let note = ObsidianMarkdownText(markdown: markdown, root: vault, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in })
            .environment(\.livePreviewTableEditor, tableEditor)
        return hostedAudio(note, recording: recording)
    }

    /// `content` with the media players and the block's coordinate space, hosted in a window
    /// that takes clicks, recording where its audio player is drawn.
    private func hostedAudio(_ content: some View, recording: URL) -> HostedAudioTable {
        let players = ReadingMediaPlayers()
        let recorder = InlinePlayerFrameRecorder()
        let note = content
            .environment(\.readingMediaPlayers, players)
            .overlayPreferenceValue(TableCellControlFrame.Key.self) { frames in
                let _ = MainActor.assumeIsolated { recorder.frames = frames }
                Color.clear.allowsHitTesting(false)
            }
            .frame(width: 700, height: 300, alignment: .topLeading)
            .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName))
        let hostingView = NSHostingView(rootView: note)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hostingView
        // SwiftUI hit-tests clicks only in a window that is ordered in.
        window.showInvisibly()
        return HostedAudioTable(window: window, hostingView: hostingView, recording: recording, players: players, recorder: recorder)
    }

    /// In Live Preview a line with an audio file among its words is drawn as reading view draws it, the player
    /// among the words, while the cursor is elsewhere: a click on the player plays it, and one on the words shows
    /// the line's source.
    func testInLivePreviewALineWithAudioAmongItsWordsPlaysInPlaceAndAClickOnTheWordsShowsItsSource() async throws {
        try write("", to: "du.mp3")
        let recording = vault.appendingPathComponent("du.mp3")
        let line = "Listen to ![[du.mp3]] and repeat it."
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: line as NSString).first)
        XCTAssertEqual(block.kind, .imageLine([.text(line)]), "the line is drawn, its audio inside its text")
        let environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { target, _ in try? VaultPath(target) }, open: { _ in }, follow: { _, _ in },
                                                 updateProperties: nil)
        let reveals = RevealCounter()
        let view = LivePreviewWidgetView(block: block, environment: environment, revealSource: { reveals.count += 1 }, reportHeight: { _ in })
        let hosted = hostedAudio(view, recording: recording)
        defer { hosted.close() }
        try await hosted.click(at: hosted.playButtonPoint, until: { hosted.players.existingPlayback(for: recording) != nil })
        XCTAssertNotNil(hosted.players.existingPlayback(for: recording), "the click reached the Play button")
        XCTAssertEqual(reveals.count, 0, "the click on the player leaves the line drawn")
        hosted.players.existingPlayback(for: recording)?.player.pause()

        // On "to", before the player.
        try await hosted.click(at: CGPoint(x: hosted.playerFrame.minX - 12, y: hosted.playerFrame.midY), until: { reveals.count > 0 })
        XCTAssertEqual(reveals.count, 1, "a click on the words shows the source")
    }

    /// A recording on this Mac needs no download, and a test run's player is muted and leaves the audio session
    /// alone (`AudioOutputRoute`), while Play still starts it.
    func testARecordingOnThisDeviceIsPlayedWithoutADownloadAndATestRunsPlayerIsMuted() async throws {
        try write("", to: "du.mp3")
        let recording = vault.appendingPathComponent("du.mp3")
        XCTAssertFalse(EmbeddedMediaDownload.isNotDownloaded(recording))
        XCTAssertFalse(EmbeddedMediaDownload.isNotDownloaded(vault.appendingPathComponent("missing.mp3")), "a file iCloud does not hold is not downloaded")
        await EmbeddedMediaDownload.makeLocal(recording)
        let playback = EmbeddedMediaPlayback(location: recording)
        XCTAssertTrue(playback.player.isMuted)
        playback.play()
        XCTAssertNotEqual(playback.player.rate, 0, "Play starts the player")
        playback.player.pause()
    }

    /// Live Preview's tables make the same player of an audio embed in a cell.
    func testLivePreviewMakesAPlayerOfAnAudioEmbedInATableCell() async throws {
        let environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { _, _ in try? VaultPath("Audio/a1l1-ch-pron-du.mp3") }, open: { _ in }, follow: { _, _ in },
                                                 updateProperties: nil)
        let preparation = await LivePreviewText.preparedResolvingEmbeds("| du |\n| - |\n| ![[a1l1-ch-pron-du.mp3]] |\n", environment: environment)
        XCTAssertFalse(preparation.hasUnresolvedEmbeds)
        let attributed = try ObsidianMarkdownParser(baseURL: vault, textSize: 17).attributedString(for: preparation.markdown)
        XCTAssertEqual(attributed.runs.compactMap(\.imageURL), [vault.appendingPathComponent("Audio/a1l1-ch-pron-du.mp3")])
    }

    /// A player squeezed into a narrow column keeps room for its button, slider and times,
    /// and is never wider than Obsidian's.
    func testInlineAudioPlayerFitsItsColumn() {
        let attachment = InlineAudioAttachment(location: vault.appendingPathComponent("a.mp3"), name: "a.mp3")
        let environment = TextEnvironmentValues()
        XCTAssertEqual(attachment.sizeThatFits(.unspecified, in: environment).width, InlineAudioAttachment.naturalWidth)
        XCTAssertEqual(attachment.sizeThatFits(ProposedViewSize(width: 220, height: nil), in: environment).width, 220)
        XCTAssertEqual(attachment.sizeThatFits(ProposedViewSize(width: 40, height: nil), in: environment).width, InlineAudioAttachment.narrowestWidth)
        XCTAssertEqual(attachment.sizeThatFits(ProposedViewSize(width: 900, height: nil), in: environment), CGSize(width: 300, height: InlineAudioAttachment.height))
        XCTAssertTrue(InlineAudioAttachment.isAudio(vault.appendingPathComponent("A.MP3")))
        XCTAssertFalse(InlineAudioAttachment.isAudio(vault.appendingPathComponent("a.png")))
        XCTAssertFalse(InlineAudioAttachment.isAudio(URL(string: "https://example.com/a.mp3")!))
    }

    /// An image narrower than its share of the note keeps its own size, and the table does
    /// not stretch to the note's width.
    func testSmallImagesInATableKeepTheirSize() async throws {
        let images = try ["a", "b"].map { name in try imageMarkdown(named: name, width: 80, height: 40) }
        let table = "| One | Two |\n| --- | --- |\n| \(images.joined(separator: " | ")) |\n"
        let cellFrames = try await tableCellFrames(ofMarkdown: table, noteWidth: 600) { cellFrames in
            cellFrames.count == 4 && (cellFrames[.init(row: 1, column: 0)]?.height ?? 0) > 40
        }
        let firstImageCell = try XCTUnwrap(cellFrames[.init(row: 1, column: 0)])
        XCTAssertGreaterThanOrEqual(firstImageCell.width, 80)
        XCTAssertLessThan(firstImageCell.width, 120, "the image's width and the cell's padding")
        XCTAssertGreaterThanOrEqual(firstImageCell.height, 40)
        XCTAssertLessThan(firstImageCell.height, 70)
    }

    /// Writes an image into the vault and returns the Markdown reading view makes for an
    /// embed of it.
    private func imageMarkdown(named name: String, width: Int, height: Int) throws -> String {
        let location = vault.appendingPathComponent("\(name).png")
        try writePNG(width: width, height: height, to: location)
        return "![\(name)](\(PreviewImageFragment.url(for: location, displaySize: nil, version: 0).absoluteString))"
    }

    /// Where the cells of the table in `markdown` lie in a note `noteWidth` wide, once they
    /// satisfy `isSettled`: images load, and the table learns the note's width, after the
    /// first layout.
    private func tableCellFrames(ofMarkdown markdown: String, noteWidth: CGFloat,
                                 isSettled: ([StructuredText.TableCell.Identifier: CGRect]) -> Bool) async throws -> [StructuredText.TableCell.Identifier: CGRect] {
        let recorder = TableCellFrameRecorder()
        let note = ObsidianMarkdownText(markdown: markdown, root: vault, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in })
            .overlayPreferenceValue(StructuredText.TableCell.BoundsKey.self) { cellBounds in
                GeometryReader { geometry in
                    // Recorded as the overlay is built: in a window that is never shown,
                    // `onChange` drops all but the first change of a frame that never ends.
                    let _ = MainActor.assumeIsolated { recorder.cellFrames = cellBounds.cells.mapValues { bounds in geometry[bounds] } }
                    Color.clear
                }
            }
            .frame(width: noteWidth, alignment: .leading)
        let hostingView = NSHostingView(rootView: note)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: noteWidth, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hostingView
        defer { window.contentView = nil }
        for _ in 0..<80 {
            hostingView.layoutSubtreeIfNeeded()
            if isSettled(recorder.cellFrames) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return recorder.cellFrames
    }

    /// The build says where each of the note's blocks starts in its text, frontmatter
    /// included, and the reading position turns the blocks' frames into the character at the
    /// top of the view, and a character back into a block to show.
    func testTheReadingViewKnowsWhichCharacterOfTheNoteIsAtItsTop() async throws {
        let source = "---\ntags: [a]\n---\n# Title\n\nFirst line\nSecond line\nThird line\nFourth line\n\n## Next\nMore\n"
        let readingBuild = try await build(source, note: "Placed.md")
        let text = source as NSString
        func offset(of line: String) -> Int { text.range(of: line).location }
        XCTAssertEqual(readingBuild.blockLocations.map(\.blockIdentifier), readingBuild.blocks.map(\.id))
        // A run of Markdown starts at its first written line, as the editor's paragraph does. Its lines include the
        // blank line under the title and the one above the next heading.
        XCTAssertEqual(readingBuild.blockLocations.map(\.noteOffset), [0, offset(of: "# Title"), offset(of: "First line"), offset(of: "## Next"), offset(of: "More")])
        let paragraph = readingBuild.blockLocations[2]
        XCTAssertEqual(paragraph.lineNoteOffsets, [offset(of: "First line") - 1, offset(of: "First line"), offset(of: "Second line"), offset(of: "Third line"),
                                                    offset(of: "Fourth line"), offset(of: "## Next") - 1])

        let position = ReadingPosition()
        position.blockLocations = readingBuild.blockLocations
        position.visibleTop = 50
        XCTAssertNil(position.topLocation(), "At the top of the note")
        position.verticalOffset = 300
        // The properties and the title scrolled away; the paragraph is half hidden.
        position.record(CGRect(x: 0, y: -400, width: 700, height: 200), ofBlock: readingBuild.blocks[0].id)
        position.record(CGRect(x: 0, y: -150, width: 700, height: 40), ofBlock: readingBuild.blocks[1].id)
        position.record(CGRect(x: 0, y: -30, width: 700, height: 160), ofBlock: paragraph.blockIdentifier)
        position.record(CGRect(x: 0, y: 150, width: 700, height: 40), ofBlock: readingBuild.blocks[3].id)
        XCTAssertEqual(position.topLocation(), offset(of: "Third line"), "Half of four lines hidden")
        // A block the lazy stack let go is not on screen, whatever frame it last had.
        position.record(CGRect(x: 0, y: -60, width: 700, height: 400), ofBlock: readingBuild.blocks[0].id)
        XCTAssertNil(position.topLocation(), "The note's first block at the top is the top of the note")
        position.forget(readingBuild.blocks[0].id)
        XCTAssertEqual(position.topLocation(), offset(of: "Third line"))

        // The offset the view reports can lag a jump to a row far down: the blocks' frames say where the view is.
        let lagging = ReadingPosition()
        lagging.blockLocations = readingBuild.blockLocations
        lagging.visibleTop = 50
        lagging.record(CGRect(x: 0, y: -30, width: 700, height: 160), ofBlock: paragraph.blockIdentifier)
        XCTAssertEqual(lagging.topLocation(), offset(of: "Third line"), "A block down the note across the top, before the view reports its offset")

        let shown = try XCTUnwrap(position.block(containing: offset(of: "Third line") + 3))
        XCTAssertEqual(shown.identifier, paragraph.blockIdentifier)
        XCTAssertEqual(shown.fractionDown, 0.5, accuracy: 0.001)
        XCTAssertEqual(position.block(containing: offset(of: "## Next"))?.identifier, readingBuild.blocks[3].id)
    }

    /// The room above a heading is part of its block. With that room under the top edge the heading shows whole: it is the
    /// line read, and a switch to the editor keeps it, not the paragraph below it.
    func testAHeadingWithOnlyItsRoomUnderTheTopEdgeIsKeptThroughASwitch() throws {
        let position = ReadingPosition()
        position.blockLocations = [ReadingBlockLocation(blockIdentifier: "heading", noteOffset: 100, lineNoteOffsets: [], isText: true),
                                   ReadingBlockLocation(blockIdentifier: "paragraph", noteOffset: 110, lineNoteOffsets: [], isText: true)]
        position.visibleTop = 50
        position.visibleHeight = 600
        position.verticalOffset = 900
        // 24 points of room, then a line whose baseline is 21 points down it, drawn 1 point under the edge.
        position.record(CGRect(x: 0, y: 27, width: 700, height: 50), roomAbove: 24, ofBlock: "heading")
        position.recordFirstBaseline(45, ofBlock: "heading")
        position.record(CGRect(x: 0, y: 94, width: 700, height: 60), ofBlock: "paragraph")
        position.recordFirstBaseline(15, ofBlock: "paragraph")
        let snapshot = try XCTUnwrap(position.switchSnapshot())
        XCTAssertEqual(snapshot.spans.first, NoteViewSpan(location: 100, top: 1, bottom: 27, firstBaseline: 21))
        // The editor's heading is 26 points tall with its baseline 20 down, its paragraph farther below than the reading view's.
        let editorSpans = [NoteViewSpan(location: 100, top: 300, bottom: 326, firstBaseline: 20), NoteViewSpan(location: 110, top: 360, bottom: 420, firstBaseline: 15)]
        let distance = try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: editorSpans))
        XCTAssertEqual(distance, 298, accuracy: 0.001, "The heading's baseline, 22 points under the edge, stays there")
        // Its letters cut by the edge: the paragraph is the one read.
        position.record(CGRect(x: 0, y: 14, width: 700, height: 50), roomAbove: 24, ofBlock: "heading")
        position.record(CGRect(x: 0, y: 81, width: 700, height: 60), ofBlock: "paragraph")
        let scrolled = try XCTUnwrap(position.switchSnapshot())
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: scrolled, incomingSpans: editorSpans)), 329, accuracy: 0.001)
    }

    /// A note that opens with a long paragraph, scrolled into it: the character at the top is the note's first, but the view
    /// is not at the note's top, and the editor went back there.
    func testANoteScrolledIntoItsFirstParagraphIsNotAtItsTop() throws {
        let position = ReadingPosition()
        position.blockLocations = [ReadingBlockLocation(blockIdentifier: "paragraph", noteOffset: 0, lineNoteOffsets: [0], isText: true)]
        position.visibleHeight = 600
        position.recordShownVerticalOffset(0, topInset: 0)
        position.recordContentTop(0)
        position.record(CGRect(x: 0, y: 0, width: 700, height: 2_000), ofBlock: "paragraph")
        XCTAssertTrue(try XCTUnwrap(position.switchSnapshot()).isAtTop)
        position.recordShownVerticalOffset(800, topInset: 0)
        position.recordContentTop(-800)
        XCTAssertEqual(position.visibleTop, 0)
        position.record(CGRect(x: 0, y: -800, width: 700, height: 2_000), ofBlock: "paragraph")
        let snapshot = try XCTUnwrap(position.switchSnapshot())
        XCTAssertFalse(snapshot.isAtTop)
        // The editor, at its top, draws the paragraph a little taller: the same part of it goes above the edge.
        let editorSpans = [NoteViewSpan(location: 0, top: 10, bottom: 2_110)]
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: snapshot, incomingSpans: editorSpans)), 850, accuracy: 0.001)
    }
}

@MainActor
private final class TableCellFrameRecorder {
    var cellFrames: [StructuredText.TableCell.Identifier: CGRect] = [:]
}

private final class InlinePlayerFrameRecorder {
    var frames: [CGRect] = []
}

/// How many times a rendered line asked to show its source.
@MainActor
private final class RevealCounter {
    var count = 0
}

/// A table holding an audio player, in a window that takes clicks.
@MainActor
private struct HostedAudioTable {
    let window: NSWindow
    let hostingView: NSView
    let recording: URL
    let players: ReadingMediaPlayers
    let recorder: InlinePlayerFrameRecorder

    /// Where the player is drawn, in the hosting view, once the table is laid out.
    var playerFrame: CGRect { recorder.frames.first ?? .null }
    /// The middle of the play button: the row's first control, 22 points wide after 10 of padding.
    var playButtonPoint: CGPoint { CGPoint(x: playerFrame.minX + 21, y: playerFrame.midY) }

    /// The same for the player at `index`, from the first row down.
    func playButtonPoint(ofPlayer index: Int) -> CGPoint {
        let frame = recorder.frames.sorted { upper, lower in upper.minY < lower.minY }[index]
        return CGPoint(x: frame.minX + 21, y: frame.midY)
    }

    /// Clicks at `point` until `isDone`, waiting first for the player to be laid out: the
    /// text loads its attachments, and the player its file, after the first layout.
    /// A click that does not reach its target yet (the player loads its file after it is
    /// drawn) is sent again.
    func click(at point: @autoclosure () -> CGPoint, until isDone: () -> Bool) async throws {
        try await waitUntil("the player is laid out in the cell", timeoutSeconds: 5, pollingIntervalSeconds: 0.05) {
            hostingView.layoutSubtreeIfNeeded()
            return !recorder.frames.isEmpty
        }
        XCTAssertEqual(playerFrame.height, InlineAudioAttachment.height, accuracy: 1, "the player is drawn in the cell")
        try await waitUntil("the click is taken", timeoutSeconds: 3, pollingIntervalSeconds: 0.05) {
            if isDone() { return true }
            try clickOnce(at: point())
            return isDone()
        }
    }

    /// One click at `point`, sent once: the second of two clicks would hide a button that needed two.
    func clickOnce(at point: CGPoint) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: hostingView.convert(point, to: nil), modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }
}
