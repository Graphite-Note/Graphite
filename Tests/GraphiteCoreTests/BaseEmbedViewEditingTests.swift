/**
 * File: BaseEmbedViewEditingTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The view an embedded base shows is written into its link alone, and a new embed of a base's view is
 *              written in the vault's link style.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class BaseEmbedViewEditingTests: XCTestCase {
    func testAnEmbedWithoutAViewGetsTheViewAfterItsBase() {
        XCTAssertEqual(BaseEmbedViewEditing.settingView("This course", ofEmbedOf: "Courses.base", in: "![[Courses.base]]"), "![[Courses.base#This course]]")
    }

    func testTheViewNamedIsReplacedAndNothingElseOfTheLinkOrTheLineChanges() {
        let source = "Before ![[Courses/Plan.base#Old|400]] after\n"
        XCTAssertEqual(BaseEmbedViewEditing.settingView("New", ofEmbedOf: "Courses/Plan.base#Old", in: source), "Before ![[Courses/Plan.base#New|400]] after\n")
    }

    func testAnEscapedPipeOfATableCellStaysWhereItWas() {
        let source = "![[Plan.base#Old\\|400]]"
        XCTAssertEqual(BaseEmbedViewEditing.settingView("New", ofEmbedOf: "Plan.base#Old", in: source), "![[Plan.base#New\\|400]]")
    }

    func testAnEmbedOfAnotherTargetOrANoteIsLeftAlone() {
        XCTAssertNil(BaseEmbedViewEditing.settingView("New", ofEmbedOf: "Other.base", in: "![[Courses.base]]"), "The note changed meanwhile.")
        XCTAssertNil(BaseEmbedViewEditing.settingView("New", ofEmbedOf: "Note", in: "![[Note]]"), "A note has headings, not views.")
        XCTAssertNil(BaseEmbedViewEditing.settingView("New", ofEmbedOf: "Photo.png", in: "![[Photo.png]]"))
    }

    func testANameNoWikilinkCanHoldMakesTheEmbedAMarkdownOne() throws {
        let written = try XCTUnwrap(BaseEmbedViewEditing.settingView("Open | Late", ofEmbedOf: "Course work/Tasks.base#Old", in: "Before ![[Course work/Tasks.base#Old]]\n"))
        XCTAssertEqual(written, "Before ![Tasks](Course%20work/Tasks.base#Open%20%7C%20Late)\n")
        let embed = try XCTUnwrap(EmbedLocator.embed(at: 10, in: written as NSString))
        XCTAssertEqual(embed.subpath, "Open | Late", "Read back as the view chosen.")
        XCTAssertEqual(BaseEmbedViewEditing.settingView("A]]B", ofEmbedOf: "Courses.base", in: "![[Courses.base|400]]"), "![400](Courses.base#A%5D%5DB)",
                       "The size or words after the bar stay.")
        XCTAssertEqual(BaseEmbedViewEditing.settingView("Plain", ofEmbedOf: embed.target, in: written), "Before ![Tasks](Course%20work/Tasks.base#Plain)\n")
    }

    func testAnEmptyNameIsRefused() {
        XCTAssertNil(BaseEmbedViewEditing.settingView("  ", ofEmbedOf: "Courses.base", in: "![[Courses.base]]"))
    }

    func testAMarkdownEmbedKeepsItsLabelAndEncodesTheView() {
        XCTAssertEqual(BaseEmbedViewEditing.settingView("This course", ofEmbedOf: "Courses.base", in: "![Courses](Courses.base)"),
                       "![Courses](Courses.base#This%20course)")
        XCTAssertEqual(BaseEmbedViewEditing.settingView("B", ofEmbedOf: "Courses.base#A", in: "![Courses](Courses.base#A)"), "![Courses](Courses.base#B)")
    }

    func testTheViewNameOfATarget() {
        XCTAssertEqual(BaseEmbedViewEditing.viewName(inTarget: "Courses.base#This course"), "This course")
        XCTAssertNil(BaseEmbedViewEditing.viewName(inTarget: "Courses.base"))
        XCTAssertNil(BaseEmbedViewEditing.viewName(inTarget: "Courses.base# "))
    }

    func testANewEmbedIsAWikilinkOfTheBaseAndItsView() {
        XCTAssertEqual(BaseEmbedViewEditing.embedText(target: "Courses.base", viewName: "This course", usesWikilinks: true), "![[Courses.base#This course]]")
        XCTAssertEqual(BaseEmbedViewEditing.embedText(target: "Courses/Plan.base", viewName: nil, usesWikilinks: true), "![[Courses/Plan.base]]")
    }

    func testANewEmbedIsMarkdownWhereTheVaultWritesMarkdownLinksOrANameCannotBeAWikilink() {
        XCTAssertEqual(BaseEmbedViewEditing.embedText(target: "My Courses.base", viewName: "This course", usesWikilinks: false),
                       "![My Courses](My%20Courses.base#This%20course)")
        XCTAssertEqual(BaseEmbedViewEditing.embedText(target: "Courses.base", viewName: "A|B", usesWikilinks: true), "![Courses](Courses.base#A%7CB)")
    }

    func testTheEmbedWrittenIsReadBackAsTheSameBaseAndView() throws {
        let text = BaseEmbedViewEditing.embedText(target: "Courses.base", viewName: "This course", usesWikilinks: true)
        let embed = try XCTUnwrap(EmbedLocator.embed(at: 3, in: text as NSString))
        XCTAssertEqual(embed.target, "Courses.base#This course")
        XCTAssertEqual(BaseEmbedViewEditing.viewName(inTarget: embed.target), "This course")
    }
}
