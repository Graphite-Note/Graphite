/**
 * File: CalloutPictures.swift
 * ---------------------------
 * Layer: Core
 * Description: Tells which of a callout's written pictures each drawn one is, so that a long press lifts the picture under
 *              the finger where the callout does not draw them all: a big table's far rows, a missing file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

/// The pictures of a callout, as its lines name them and as its view draws them.
public enum CalloutPictures {
    /// Which of `pictures`, a callout's in the note's order, each drawn picture is, from the names of the drawn files in
    /// the order they are drawn. Not every written picture is drawn: a big table draws only the rows near the visible
    /// part, and a missing file or one of the web has no picture of the vault. Drawn pictures are therefore matched file
    /// by file; nil for one whose file is written more often than it is drawn, as it could be either.
    public static func written(_ pictures: [EmbedReference], drawnAs fileNames: [String]) -> [Int?] {
        func comparable(_ fileName: String) -> String { fileName.precomposedStringWithCanonicalMapping.lowercased() }
        let written = Dictionary(grouping: pictures.indices) { index in
            let path = WikiLinkResolver.pathPart(pictures[index].target)
            return comparable(((pictures[index].isWiki ? path : path.removingPercentEncoding ?? path) as NSString).lastPathComponent)
        }
        let drawn = Dictionary(grouping: fileNames.indices) { index in comparable(fileNames[index]) }
        return fileNames.indices.map { index in
            let name = comparable(fileNames[index])
            guard let writtenIndices = written[name], let drawnIndices = drawn[name], writtenIndices.count == drawnIndices.count,
                  let place = drawnIndices.firstIndex(of: index) else { return nil }
            return writtenIndices[place]
        }
    }
}
