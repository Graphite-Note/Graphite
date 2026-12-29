/**
 * File: MovedEmbedPicture.swift
 * -----------------------------
 * Layer: Core
 * Description: The one picture a lifted embed takes along, which a property it is let go on can link to.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation

extension MovedEmbed {
    /// Nil for another embed and for a row of pictures lifted whole.
    public func picture(in text: NSString) -> EmbedReference? {
        switch self {
        case .block(let block): Self.onlyPicture(onLineAt: block.range.location, in: text)
        case .calloutLine(let line): Self.onlyPicture(onLineAt: line.location, in: text)
        case .pictureInRow(_, let embed):
            EmbedMoveEditing.pictureEmbeds(onLineAt: embed.location, in: text).first { picture in picture.range == embed }
        }
    }

    private static func onlyPicture(onLineAt location: Int, in text: NSString) -> EmbedReference? {
        let pictures = EmbedMoveEditing.pictureEmbeds(onLineAt: location, in: text)
        return pictures.count == 1 ? pictures[0] : nil
    }
}
