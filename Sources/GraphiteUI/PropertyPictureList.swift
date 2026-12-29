/**
 * File: PropertyPictureList.swift
 * -------------------------------
 * Layer: UI
 * Description: What a property's picture picker lists: the note's own pictures, then the vault's, newest first and read a
 *              page at a time, or those a search finds.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

@MainActor @Observable
final class PropertyPictureList {
    /// The pictures of the note, in reading order.
    private(set) var picturesOfTheNote: [VaultPath] = []
    /// The vault's pictures read so far, newest first.
    private(set) var newestPictures: [VaultPath] = []
    /// The search `matches` answers; nil before the first one.
    private(set) var searchedQuery: String?
    private(set) var matches: [VaultPath] = []
    /// The files the property links to already.
    private(set) var linkedFiles: Set<VaultPath> = []
    private(set) var hasLoaded = false
    @ObservationIgnored private var end: NewestFilesPage.End?
    @ObservationIgnored private var isReadingAPage = false

    /// The next page is read once this many pictures or fewer are below the one that came on screen.
    private static let picturesLeftBeforeTheNextPage = 40

    func load(_ pictures: PropertyPictureAccess, for pick: PropertyPicturePick) async {
        guard !hasLoaded else { return }
        let page = await pictures.newestPictures(nil)
        let linked = await pictures.linkedFiles(pick.key)
        let noteFiles = await pictures.picturesOfTheNote()
        // Shown together: the note's pictures come first, and would push the others down under a finger.
        picturesOfTheNote = noteFiles
        linkedFiles = Set(linked)
        newestPictures = page.files
        end = page.end
        hasLoaded = true
    }

    /// The picture at `index` of the vault's came on screen.
    func showsPicture(at index: Int, of pictures: PropertyPictureAccess) async {
        guard !isReadingAPage, let end, index + Self.picturesLeftBeforeTheNextPage >= newestPictures.count else { return }
        isReadingAPage = true
        defer { isReadingAPage = false }
        let page = await pictures.newestPictures(end)
        // One changed since the first page comes again with its new time.
        let listed = Set(newestPictures)
        newestPictures += page.files.filter { path in !listed.contains(path) }
        self.end = page.end
    }

    func search(_ query: String, in pictures: PropertyPictureAccess) async {
        guard !query.isEmpty else { matches = []; searchedQuery = nil; return }
        let found = await pictures.picturesMatching(query)
        guard !Task.isCancelled else { return }
        matches = found
        searchedQuery = query
    }

    /// The note's pictures whose name holds the text searched for.
    func picturesOfTheNote(matching query: String) -> [VaultPath] {
        query.isEmpty ? picturesOfTheNote : picturesOfTheNote.filter { path in path.name.localizedStandardContains(query) }
    }
}
