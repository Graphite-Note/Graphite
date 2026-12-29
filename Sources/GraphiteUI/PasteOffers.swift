/**
 * File: PasteOffers.swift
 * -----------------------
 * Layer: UI
 * Description: How often a finger's tap on a PDF's page has offered to paste what was copied, so a tap now and then
 *              doesn't go on offering it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation

/// Counts the times one copy was offered. The lasso's tap and ⌘V paste it at any time.
struct PasteOffers {
    /// A tap in the wrong place, or one that closed the menu, leaves another try.
    static let limit = 3
    /// How long the menu waits for a second tap, about as long as a double tap's taps may be apart.
    static let secondTapWait: TimeInterval = 0.35

    /// The pasteboard's count of changes, which tells one copy from the next.
    private(set) var changeCount = 0
    private(set) var offerCount = 0

    func canOffer(changeCount: Int) -> Bool {
        changeCount != self.changeCount || offerCount < Self.limit
    }

    mutating func wasOffered(changeCount: Int) {
        if changeCount != self.changeCount { self = PasteOffers(changeCount: changeCount) }
        offerCount += 1
    }

    /// Once pasted here, a copy is not offered here again.
    mutating func wasPasted(changeCount: Int) {
        self = PasteOffers(changeCount: changeCount, offerCount: Self.limit)
    }
}
