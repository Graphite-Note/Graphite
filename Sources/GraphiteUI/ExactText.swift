/**
 * File: ExactText.swift
 * ---------------------
 * Layer: UI
 * Description: A note's text compared by the characters it holds, which is quick in a long note whatever its language.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A whole note's text, equal to another when both hold the same characters in the same form.
///
/// Swift's `==` takes two spellings of an accented letter (`é`, and `e` with an accent after it) as equal. For a text that
/// came from a text view and holds any character outside ASCII, it finds that out by normalizing both texts from their
/// start: 5 to 14 ms for 120,000 characters, where an English text takes a few microseconds. Observation, SwiftUI's
/// `onChange` and `task(id:)` each compare the old text with the new one, so one key in a long French note cost several
/// times that. Comparing the characters takes 0.05 ms, and nothing when the lengths differ. It is the right question too:
/// a note rewritten in the other spelling has changed, and is to be saved.
struct ExactText: Equatable, Sendable {
    let string: String

    init(_ string: String) { self.string = string }

    static func == (firstText: ExactText, secondText: ExactText) -> Bool { firstText.string.isExactly(secondText.string) }
}

extension String {
    /// Whether both texts hold the same characters in the same form (`ExactText`).
    func isExactly(_ otherText: String) -> Bool { (self as NSString).isEqual(to: otherText) }
}
