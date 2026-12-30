/**
 * File: CanvasFileSearch.swift
 * ----------------------------
 * Layer: UI
 * Description: What Add Note and Add Media from Vault list on a canvas: the recent files, then the files found for the words
 *              typed, with the words the list belongs to.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import GraphiteCore
import Observation

/// The files `CanvasFilePicker` lists. The list stays as it is until the words in the field have their answer, so nothing is
/// said to be missing before it was looked for.
@MainActor @Observable final class CanvasFileSearch {
    private(set) var paths: [VaultPath] = []
    /// The words `paths` was found for; empty for the recent files.
    private(set) var answeredWords = ""
    /// The words asked for last, whose answer is the only one that is shown.
    @ObservationIgnored private var wantedWords = ""

    /// The words a search answered with no file at all. Nil while the list has files, while nothing was looked for, and while
    /// the first answer is on its way.
    var wordsWithoutAnyFile: String? { paths.isEmpty && !answeredWords.isEmpty ? answeredWords : nil }

    func showRecentFiles(_ recentFiles: [VaultPath]) {
        wantedWords = ""
        answeredWords = ""
        paths = recentFiles
    }

    /// Looks for `words` at once and shows what `find` answers, unless other words were asked for meanwhile. There is no wait
    /// between letters: the index answers among 100,000 files in less time than the next letter takes, and a search that is no
    /// longer wanted is cancelled.
    /// - Throws: What `find` throws; the list then stays as it was.
    func look(for words: String, find: (String) async throws -> [VaultPath]) async throws {
        wantedWords = words
        let foundPaths = try await find(words)
        guard wantedWords == words else { return }
        paths = foundPaths
        answeredWords = words
    }
}
