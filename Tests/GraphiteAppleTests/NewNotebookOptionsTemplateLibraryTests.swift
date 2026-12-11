/**
 * File: NewNotebookOptionsTemplateLibraryTests.swift
 * --------------------------------------------------
 * Layer: Tests
 * Description: A paper or cover of the Templates folder chosen in the New Notebook options, beside the built-in ones.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteApple

final class NewNotebookOptionsTemplateLibraryTests: XCTestCase {
    private var planner: VaultPath { get throws { try VaultPath("Templates/Paper/Planner.pdf") } }

    private func options() -> NewNotebookOptions {
        NewNotebookOptions(paperChoice: .dotted, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait), pageCount: 3)
    }

    func testChoosingATemplateKeepsTheBuiltInPaperForLater() throws {
        var chosen = options()
        chosen.choose(paperTemplate: try planner)
        XCTAssertEqual(chosen.paperTemplatePath, try planner)
        XCTAssertEqual(chosen.paperChoice, .dotted)
    }

    func testChoosingABuiltInPaperReplacesTheTemplate() throws {
        var chosen = options()
        chosen.choose(paperTemplate: try planner)
        chosen.choose(.ruledNarrow)
        XCTAssertNil(chosen.paperTemplatePath)
    }

    func testAGalleryPictureOfAPaperIsNeverOfATemplate() throws {
        var chosen = options()
        chosen.choose(paperTemplate: try planner)
        XCTAssertNil(chosen.choosing(.blank).paperTemplatePath)
    }

    func testATemplatesSizeIsItsOwnSoTheChosenSizeIsNotChecked() throws {
        var chosen = NewNotebookOptions(paperChoice: .dotted, paperStyle: PaperSpecification(), pageSize: .custom(widthPoints: 5, heightPoints: 5), pageCount: 3)
        XCTAssertEqual(chosen.problem, .pageSizeOutOfRange)
        chosen.choose(paperTemplate: try planner)
        XCTAssertNil(chosen.problem)
        chosen.pageCount = 0
        XCTAssertEqual(chosen.problem, .pageCountOutOfRange)
    }

    func testACoverIsAColorOrATemplateOfTheFolder() throws {
        var chosen = options()
        let cover = try VaultPath("Templates/Covers/Linen.png")
        chosen.cover = .template(cover)
        XCTAssertEqual(chosen.cover, .template(cover))
        chosen.cover = .color(.green)
        XCTAssertEqual(chosen.cover, .color(.green))
    }
}
