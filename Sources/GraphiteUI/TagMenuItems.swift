/**
 * File: TagMenuItems.swift
 * ------------------------
 * Layer: UI
 * Description: A tag's context menu wherever a tag shows (the Tags panel, the links panel's Tags, a tag chip in a note's
 *              properties): Search for Tag, Add to Search, Show in Graph and Copy Tag.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

import SwiftUI

/// The entries of a tag's context menu, the same in every place a tag shows. An entry whose action is nil is left out.
struct TagMenuItems: View {
    /// The tag without its `#`.
    let tag: String
    var search: (() -> Void)?
    /// Adds the tag to the search already made, so the notes with every tag added are listed.
    var addToSearch: (() -> Void)?
    /// Opens the graph filtered to the tag; nil while the graph is off.
    var showInGraph: (() -> Void)?

    var body: some View {
        if let search { Button("Search for Tag", systemImage: "magnifyingglass", action: search) }
        if let addToSearch { Button("Add to Search", systemImage: "plus.magnifyingglass", action: addToSearch) }
        if let showInGraph { Button("Show in Graph", systemImage: "point.3.connected.trianglepath.dotted", action: showInGraph) }
        Button("Copy Tag", systemImage: "doc.on.doc") { Pasteboard.copy("#" + tag) }
    }
}
