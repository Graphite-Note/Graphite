/**
 * File: WholeVaultReadingsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The graph and the map's notes are read once per change of structure, and never of a vault left meanwhile.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

/// The readings alone, over vaults that count what is read of them: no index and no workspace is made.
@MainActor
final class WholeVaultReadingsTests: XCTestCase {
    /// A vault of one linked pair of notes and one place, in place of an index.
    @MainActor
    private final class CountedVault {
        var graphReadCount = 0
        var placesReadCount = 0
        var failure: CocoaError?
        /// Runs in the middle of a read, as the window may open another vault then.
        var duringRead: () -> Void = {}

        var openVault: WholeVaultReadings.OpenVault {
            WholeVaultReadings.OpenVault(index: ObjectIdentifier(self), readLinkGraph: { @MainActor [self] in
                graphReadCount += 1
                try endRead()
                return LinkGraph(nodes: [], edges: [])
            }, readPlacedNotes: { @MainActor [self] _ in
                placesReadCount += 1
                try endRead()
                return []
            })
        }

        private func endRead() throws {
            duringRead()
            if let failure { throw failure }
        }
    }

    private let firstVault = CountedVault()
    private let nextVault = CountedVault()
    private var shownVault: CountedVault?
    private var readings: WholeVaultReadings!

    override func setUp() async throws {
        shownVault = firstVault
        readings = WholeVaultReadings(openVault: { [weak self] in self?.shownVault?.openVault })
    }

    func testTheGraphIsReadAgainOnlyForAnotherStructure() async throws {
        for _ in 1...2 { _ = try await readings.linkGraph(atStructureVersion: 1) }
        XCTAssertEqual(firstVault.graphReadCount, 1)
        _ = try await readings.linkGraph(atStructureVersion: 2)
        XCTAssertEqual(firstVault.graphReadCount, 2)
    }

    func testThePlacedNotesAreReadAgainForAnotherStructureOrOtherProperties() async throws {
        for _ in 1...2 { _ = try await readings.placedNotes(propertyNames: ["place"], atStructureVersion: 1) }
        XCTAssertEqual(firstVault.placesReadCount, 1)
        _ = try await readings.placedNotes(propertyNames: ["birthplace"], atStructureVersion: 1)
        XCTAssertEqual(firstVault.placesReadCount, 2)
        _ = try await readings.placedNotes(propertyNames: ["birthplace"], atStructureVersion: 2)
        XCTAssertEqual(firstVault.placesReadCount, 3)
    }

    /// Two vaults can have the same structure version (HUNT-384).
    func testTheNextVaultsGraphIsReadThoughItsStructureVersionIsTheSame() async throws {
        _ = try await readings.linkGraph(atStructureVersion: 1)
        shownVault = nextVault
        _ = try await readings.linkGraph(atStructureVersion: 1)
        XCTAssertEqual(nextVault.graphReadCount, 1)
    }

    func testAGraphOfAVaultLeftWhileItWasReadIsNeitherGivenNorKept() async throws {
        firstVault.duringRead = { [unowned self] in shownVault = nextVault }
        let staleGraph = try await readings.linkGraph(atStructureVersion: 1)
        XCTAssertNil(staleGraph)

        firstVault.duringRead = {}
        shownVault = firstVault
        let graph = try await readings.linkGraph(atStructureVersion: 1)
        XCTAssertNotNil(graph)
        XCTAssertEqual(firstVault.graphReadCount, 2, "The answer that came too late was not kept.")
    }

    func testAFailureIsToldOnlyOfTheVaultStillShown() async throws {
        firstVault.failure = CocoaError(.fileReadCorruptFile)
        do {
            _ = try await readings.linkGraph(atStructureVersion: 1)
            XCTFail("The shown vault's failure is thrown.")
        } catch { XCTAssertEqual((error as? CocoaError)?.code, .fileReadCorruptFile) }

        firstVault.duringRead = { [unowned self] in shownVault = nextVault }
        let graphOfTheVaultLeft = try await readings.linkGraph(atStructureVersion: 1)
        XCTAssertNil(graphOfTheVaultLeft)
    }

    func testWithoutAVaultNothingIsRead() async throws {
        shownVault = nil
        let graph = try await readings.linkGraph(atStructureVersion: 1)
        let notes = try await readings.placedNotes(propertyNames: ["place"], atStructureVersion: 1)
        XCTAssertNil(graph)
        XCTAssertNil(notes)
    }

    func testLeavingAVaultForgetsItsGraphAndWhereItsNodesWere() async throws {
        _ = try await readings.linkGraph(atStructureVersion: 1)
        readings.rememberGraphPositions(["Note.md": SIMD2(1, 2)])
        readings.rememberGraphPositions(["Note.md": SIMD2(3, 4), "Other.md": SIMD2(5, 6)])
        XCTAssertEqual(readings.graphPositions, ["Note.md": SIMD2(3, 4), "Other.md": SIMD2(5, 6)])

        readings.forgetVault()
        XCTAssertEqual(readings.graphPositions, [:])
        _ = try await readings.linkGraph(atStructureVersion: 1)
        XCTAssertEqual(firstVault.graphReadCount, 2)
    }
}
