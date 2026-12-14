/**
 * File: ReadingBlockContents.swift
 * --------------------------------
 * Layer: UI
 * Description: What a note's rendered blocks hold, searched through callouts and transclusions: the audio and video files
 *              they embed, and whether an embed is missing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */

import Foundation

extension MarkdownPreview {
    /// The audio and video files the blocks embed.
    static func mediaLocations(in blocks: [RenderedBlock]) -> Set<URL> {
        blocks.reduce(into: Set<URL>()) { locations, block in
            switch block {
            case .video(_, let location), .audio(_, let location, _): locations.insert(location)
            case .callout(_, _, _, _, let body), .transclusion(_, _, _, let body): locations.formUnion(mediaLocations(in: body))
            default: break
            }
        }
    }

    static func containsMissingEmbed(_ blocks: [RenderedBlock]) -> Bool {
        blocks.contains { block in
            switch block {
            case .missingEmbed: true
            case .callout(_, _, _, _, let body), .transclusion(_, _, _, let body): containsMissingEmbed(body)
            default: false
            }
        }
    }
}
