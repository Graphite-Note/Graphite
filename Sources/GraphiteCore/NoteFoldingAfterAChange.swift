/**
 * File: NoteFoldingAfterAChange.swift
 * -----------------------------------
 * Layer: Core
 * Description: Keeps a note's folds with their lines when its text changes where no editor followed the change: in another
 *              window, by a synced copy or by another program.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

extension NoteFolding {
    /// The folds of a note whose text changed where no editor followed it, `replacedRange` of `oldText` for `insertedRange` of
    /// `newText`. Each goes with its line, as a key counts the headings of the same text: one more above took the fold, and
    /// a heading given another name opened. A section with the text it had is the same one; else its line's place tells.
    public static func foldedKeys(_ foldedKeys: Set<String>, following oldText: String, to newText: String, replacing replacedRange: NSRange,
                                  with insertedRange: NSRange) -> Set<String> {
        guard !foldedKeys.isEmpty else { return foldedKeys }
        let oldSource = oldText as NSString, newSource = newText as NSString
        if keepsKeys(foldedKeys, across: replacedRange, replacementLength: insertedRange.length, before: oldSource, after: newSource) { return foldedKeys }
        let folded = regions(in: oldText).filter { region in foldedKeys.contains(region.key) }
        guard !folded.isEmpty else { return foldedKeys }
        let newRegions = regions(in: newText)
        func textOfWhole(_ region: FoldableRegion, in source: NSString) -> String {
            source.substring(with: NSUnionRange(region.headerRange, region.hiddenRange))
        }
        let keysByWholeText = Dictionary(newRegions.map { region in (textOfWhole(region, in: newSource), [region.key]) }, uniquingKeysWith: +)
        let keysByLineStart = Dictionary(newRegions.map { region in (region.headerRange.location, region.key) }) { firstKey, _ in firstKey }
        let lengthChange = insertedRange.length - replacedRange.length
        var keys = foldedKeys.subtracting(folded.map(\.key))
        for region in folded {
            let start = region.headerRange.location
            if let same = keysByWholeText[textOfWhole(region, in: oldSource)], same.count == 1 {
                keys.formUnion(same)
            } else if let key = (start >= NSMaxRange(replacedRange) ? keysByLineStart[start + lengthChange] : nil) ?? keysByLineStart[start] {
                keys.insert(key)
            }
        }
        return keys
    }
}
