/**
 * File: PropertyChipIdentityTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A property's chips keep their identity when one is removed, so the others move instead of taking its
 *              words.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
@testable import GraphiteUI

@MainActor
final class PropertyChipIdentityTests: XCTestCase {
    func testTheChipsAfterARemovedOneKeepTheirIdentity() {
        let before = PropertyItems.identified(["pear", "plum", "quince"]).map(\.id)
        let after = PropertyItems.identified(["pear", "quince"]).map(\.id)
        XCTAssertEqual(after, [before[0], before[2]])
    }

    func testTheSameWordsTwiceAreTwoChips() {
        let items = PropertyItems.identified(["pear", "pear"])
        XCTAssertEqual(Set(items.map(\.id)).count, 2)
        XCTAssertEqual(items.map(\.index), [0, 1])
    }
}
