/**
 * File: BaseNewItemPathCandidatesTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The paths New tries for a base's `newItemTemplate` and `newItemFolder` from the vault root the base is
 *              opened under: the larger vault, the vault of its section, and the vault of one folder inside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import XCTest
@testable import GraphiteCore

final class BaseNewItemPathCandidatesTests: XCTestCase {
    private func paths(_ rawValues: [String]) throws -> [VaultPath] {
        try rawValues.map { rawValue in try VaultPath(rawValue) }
    }

    func testTheWrittenPathComesFirstThenTheFoldersAboveTheBaseNearestFirstThenShorterTailsAtTheRoot() throws {
        let candidates = BaseNewItemPathCandidates.candidates(written: "Plans/places/_Template place.md",
                                                              baseFile: try VaultPath("Life/Plans/Plans.base"))
        XCTAssertEqual(candidates, try paths([
            "Plans/places/_Template place.md",
            "Life/Plans/Plans/places/_Template place.md",
            "Life/Plans/places/_Template place.md",
            "places/_Template place.md",
            "_Template place.md",
        ]))
    }

    func testABaseAtTheVaultRootTriesTheWrittenPathThenItsTails() throws {
        let candidates = BaseNewItemPathCandidates.candidates(written: "Life/Plans/places", baseFile: try VaultPath("Plans.base"))
        XCTAssertEqual(candidates, try paths(["Life/Plans/places", "Plans/places", "places"]))
        let writtenHere = BaseNewItemPathCandidates.candidates(written: "Life/Plans/places", baseFile: try VaultPath("Life/Plans.base"),
                                                               isWrittenFromThisRoot: true)
        XCTAssertEqual(writtenHere, try paths(["Life/Plans/places", "Life/Life/Plans/places"]))
    }

    /// The vault `Life/Plans` has a folder `Plans` too: the path may be written from the vault around it.
    func testAVaultHoldingAFolderOfItsOwnNameStillTriesTheEndOfThePath() throws {
        let baseFile = try VaultPath("Plans.base")
        XCTAssertEqual(BaseNewItemPathCandidates.candidates(written: "Plans/places", baseFile: baseFile, isWrittenFromThisRoot: true,
                                                            foldersAboveRoot: ["/", "Life", "Plans"]), try paths(["Plans/places", "places"]))
        XCTAssertEqual(BaseNewItemPathCandidates.candidates(written: "Life/Plans/places", baseFile: baseFile, isWrittenFromThisRoot: true,
                                                            foldersAboveRoot: ["/", "Life", "Plans"]), try paths(["Life/Plans/places", "places"]))
        XCTAssertEqual(BaseNewItemPathCandidates.candidates(written: "Plans/places", baseFile: baseFile, isWrittenFromThisRoot: true,
                                                            foldersAboveRoot: ["/", "Life", "Vault"]), try paths(["Plans/places"]))
    }

    func testSlashesAreNormalizedAndAPathIsListedOnce() throws {
        let candidates = BaseNewItemPathCandidates.candidates(written: "/places//", baseFile: try VaultPath("places/Plans.base"))
        XCTAssertEqual(candidates, try paths(["places", "places/places"]))
        let repeated = BaseNewItemPathCandidates.candidates(written: "A/A", baseFile: try VaultPath("A/Plans.base"))
        XCTAssertEqual(repeated, try paths(["A/A", "A/A/A", "A"]))
    }

    func testTheVaultRootAndAPathOutsideTheVaultHaveNoCandidates() throws {
        let baseFile = try VaultPath("Life/Plans/Plans.base")
        XCTAssertEqual(BaseNewItemPathCandidates.candidates(written: "/", baseFile: baseFile), [])
        XCTAssertEqual(BaseNewItemPathCandidates.candidates(written: "", baseFile: baseFile), [])
        XCTAssertEqual(BaseNewItemPathCandidates.candidates(written: "../outside", baseFile: baseFile), [])
    }
}
