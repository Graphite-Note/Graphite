/**
 * File: BaseEmbedLink.swift
 * -------------------------
 * Layer: Core
 * Description: The embed that shows one view of a base inside a note, as Obsidian writes it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/11/2026
 */

import Foundation

/// `![[Courses/Assignments.base#This course]]`: a base embedded in a note at one of its views, by the base's vault path
/// so the embed reaches it from any note. In the note, `this` is the embedding note. A name no Wikilink can hold (`C#`) makes
/// it a Markdown embed.
public enum BaseEmbedLink {
    public static func text(basePath: VaultPath, viewName: String?) -> String {
        BaseEmbedViewEditing.embedText(target: basePath.rawValue, viewName: viewName, usesWikilinks: true)
    }
}
