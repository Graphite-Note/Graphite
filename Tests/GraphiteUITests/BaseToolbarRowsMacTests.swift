/**
 * File: BaseToolbarRowsMacTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The Mac's base bar is one row where the pane is wide enough and two in a narrow one, whatever its
 *              buttons count.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class BaseToolbarRowsMacTests: XCTestCase {
    /// A base with a filter of its own: a new base that shows every file has no controls yet.
    private static let base = "filters:\n  and:\n    - file.ext == \"md\"\nviews:\n  - type: table\n    name: All courses\n"
    /// Below the two rows' height.
    private static let oneRowMaximumHeight: CGFloat = 50

    private func loadedModel(base: String) async throws -> BaseDocumentModel {
        let vault = try TemporaryVault.make(prefix: "BaseToolbarRows", files: ["Note.md": "---\nstatus: open\n---\nText", "Library.base": base], for: self).root
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let path = try VaultPath("Library.base")
        let model = BaseDocumentModel(source: .file(path), contextPath: path, store: VaultStore(root: vault), index: index)
        await model.reload()
        XCTAssertNil(model.loadErrorMessage)
        return model
    }

    private func barHeight(of model: BaseDocumentModel, width: CGFloat, isEmbedded: Bool = false) -> CGFloat {
        let bar = BaseToolbar(model: model, controls: BaseControls(), vaultChoices: model.vaultChoices(services: nil), isEmbedded: isEmbedded,
                              openBase: { _, _ in }, editView: {}, deleteView: {})
        return NSHostingController(rootView: bar).sizeThatFits(in: CGSize(width: width, height: 400)).height
    }

    func testAWidePaneHasOneRowAndANarrowOneTwoInATabAndInANote() async throws {
        let model = try await loadedModel(base: Self.base)
        for isEmbedded in [false, true] {
            let wideHeight = barHeight(of: model, width: 940, isEmbedded: isEmbedded)
            let narrowHeight = barHeight(of: model, width: 520, isEmbedded: isEmbedded)
            XCTAssertLessThan(wideHeight, Self.oneRowMaximumHeight, "One row.")
            XCTAssertGreaterThan(narrowHeight, wideHeight + 20, "The controls have a row of their own.")
        }
    }

    func testABaseInANoteAsWideAsTheReadableLineHasOneRow() async throws {
        let model = try await loadedModel(base: Self.base)
        XCTAssertLessThan(barHeight(of: model, width: 730, isEmbedded: true), Self.oneRowMaximumHeight)
    }

    func testAFilterAndASortSetInTheViewDoNotMoveTheRows() async throws {
        let plain = try await loadedModel(base: Self.base)
        let filtered = try await loadedModel(base: Self.base + "    filters:\n      and:\n        - status == \"open\"\n"
                                                + "    sort:\n      - property: file.name\n        direction: ASC\n")
        let atTheLimit = BaseToolbarLayout.oneRowMinimumWidth + 40
        XCTAssertEqual(barHeight(of: filtered, width: atTheLimit), barHeight(of: plain, width: atTheLimit))
        XCTAssertLessThan(barHeight(of: filtered, width: atTheLimit), Self.oneRowMaximumHeight)
    }
}
#endif
