/**
 * File: WorkspaceTagsAndProperties.swift
 * --------------------------------------
 * Layer: UI
 * Description: The vault's tags and properties for the sidebar lists, and searching for one.
 *
 * Authors: Bahey Shalash
 * Version: 0.18
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

/// A property used somewhere in the vault, as the Properties view lists it.
struct PropertySummary: Identifiable, Equatable {
    let key: String
    let fileCount: Int
    let type: PropertyType
    var id: String { key.lowercased() }
}

/// Each property's values as last read for suggestions, most used first, with the index and version they were read at: a
/// keystroke filters them in memory instead of reading up to 20,000 rows of the index again.
struct PropertyValueSuggestionCache {
    let key: SuggestionCacheKey
    var valuesByKey: [String: [PropertyValueCount]]
}

/// What the suggestions read once are kept for: the index they were read from and its version. The version alone can be
/// the same in the vault a window left, whose index stays until the next one's is open (HUNT-384).
struct SuggestionCacheKey: Equatable {
    let index: ObjectIdentifier?
    let indexVersion: Int
}

/// Obsidian's Tags view and Properties view over the whole vault.
extension WorkspaceModel {
    /// Every tag with the notes using it; with `nested`, every level of nested tags, each
    /// counting the notes under it.
    func vaultTags(nested: Bool) async throws -> [TagCount] {
        guard let index else { return [] }
        return nested ? try await index.nestedTagCounts() : try await index.tags(matching: "", limit: Self.maximumListedTags)
    }

    private static var maximumListedTags: Int { 100_000 }

    func vaultProperties() async throws -> [PropertySummary] {
        guard let index, let store else { return [] }
        let usages = try await index.propertyUsages()
        let declaredTypes = await store.propertyTypes()
        return usages.map { usage in
            PropertySummary(key: usage.key, fileCount: usage.fileCount,
                            type: NoteProperties.type(ofKey: usage.key, sampleValues: usage.sampleValues, declaredTypes: declaredTypes))
        }
    }

    /// The vault's property names, values and tags suggested while they are typed, read from the index. The workspace is
    /// held weakly: the suggestions live in editors and panels that the workspace outlives.
    var propertySuggestions: PropertySuggestions { propertySuggestions(linkingFrom: nil) }

    /// `propertySuggestions` whose `[[` links are written as the vault's link format writes them from `notePath`.
    func propertySuggestions(linkingFrom notePath: VaultPath?) -> PropertySuggestions {
        var suggestions = PropertySuggestions(vaultTags: { [weak self] query, limit in
            let tags = VaultIndex.tags(await self?.cachedTagCounts() ?? [], matching: query, limit: limit)
            return tags.map { tagCount in (tagCount.tag, tagCount.fileCount) }
        }, vaultValues: { [weak self] name, query, limit in
            let values = VaultIndex.propertyValues(await self?.cachedPropertyValues(of: name) ?? [], matching: query, limit: limit)
            return values.map { value in (value.value, value.fileCount, value.isText) }
        }, vaultNames: { [weak self] in
            await self?.cachedPropertySummaries() ?? []
        })
        suggestions.vaultNotes = { [weak self] query, limit in
            guard let self else { return [] }
            let root = self.folderAccess?.root
            return await self.filesToSuggest(for: query, linkingFrom: notePath, limit: limit).map { match in
                let name = VaultIndex.switcherName(match.path), kind = DocumentKind(path: match.path)
                // The index's own path, which leaves no vault: no folder is looked up for each of the rows.
                let pictureLocation = kind == .image ? root?.appendingPathComponent(match.path.rawValue, isDirectory: false) : nil
                return PropertySuggestions.Suggestion(text: name, fileCount: 0, systemImage: kind.systemImage, title: match.alias ?? name,
                                                      pictureLocation: pictureLocation, path: match.path)
            }
        }
        suggestions.linkToFile = { [weak self] path in
            await self?.propertyLink(to: path, from: notePath) ?? LinkRewriter.propertyLink(to: path, target: path.rawValue)
        }
        return suggestions
    }

    /// The link a property of `notePath` names `path` with, in the vault's link format; without a note, by the name alone
    /// where that is enough. Asked of the whole vault: a file of the same name need not match what was typed.
    func propertyLink(to path: VaultPath, from notePath: VaultPath?) async -> String {
        let target: String
        if let notePath {
            target = await linkTarget(for: path, from: notePath, isForWikilink: true)
        } else if await isNameUnique(path, from: path) {
            target = VaultIndex.switcherName(path)
        } else {
            target = DocumentKind(path: path) == .markdown ? String(path.rawValue.dropLast(3)) : path.rawValue
        }
        return LinkRewriter.propertyLink(to: path, target: target)
    }

    /// `propertySuggestions` for the Properties panel and the Bases sheet.
    var propertySuggestionLookup: PropertySuggestionLookup { PropertySuggestionLookup(suggestions: propertySuggestions) }

    /// The files a `[[` link can name, with the alias that matched: those `query` finds, and before anything is typed the
    /// notes linked in the note, those opened lately and then the vault's, without the note itself.
    private func filesToSuggest(for query: String, linkingFrom notePath: VaultPath?, limit: Int) async -> [(path: VaultPath, alias: String?)] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            let linked = if let notePath { await filesLinked(inNoteAt: notePath) } else { [VaultPath]() }
            let notes = (try? await notesToLink(matching: "", from: notePath, listedNoteCount: limit)) ?? [] // No answer, no notes.
            var seenPaths: Set<VaultPath> = []
            return (linked.filter { path in DocumentKind(path: path) == .markdown } + notes)
                .filter { path in path != notePath && seenPaths.insert(path).inserted }.prefix(limit).map { path in (path, nil) }
        }
        let matches = (try? await index?.quickSwitcherMatches(for: query, limit: limit)) ?? [] // No answer, no notes.
        return matches.map { match in (match.path, match.alias) }
    }

    /// `propertySuggestionLookup` for a note's Properties panel, whose `[[` links name notes from `notePath`, with the
    /// vault's Select and Status choices and the type menu's writing of `.obsidian/types.json`.
    /// - Parameter session: The open note, whose properties take pictures from a picker.
    func propertySuggestionLookup(linkingFrom notePath: VaultPath, picturesInto session: MarkdownSession? = nil) -> PropertySuggestionLookup {
        var lookup = PropertySuggestionLookup(suggestions: propertySuggestions(linkingFrom: notePath))
        lookup.pictures = session.map(propertyPictureAccess)
        lookup.choices = propertyChoiceAccess
        lookup.propertySets = propertySetAccess
        lookup.placePropertyNames = { [weak self] in await self?.placePropertyNames() ?? PlacedNote.defaultPropertyNames }
        lookup.placedCoordinates = { [weak self] in await self?.placedNotes()?.map(\.coordinate) ?? [] }
        if preferences.isEnabled(.map) { lookup.showOnMap = { [weak self] in self?.showOnMap(notePath) } }
        lookup.setVaultType = { [weak self] key, type in Task { await self?.setPropertyType(type, forKey: key) } }
        lookup.pictureLocation = { [weak self] linkTarget in
            guard let self, let path = await self.resolveLinkDuringScan(linkTarget, from: notePath) else { return nil }
            return path.pictureLocation(in: self.folderAccess?.root)
        }
        return lookup
    }

    /// What the suggestions read once are kept for.
    var suggestionCacheKey: SuggestionCacheKey {
        SuggestionCacheKey(index: index.map(ObjectIdentifier.init), indexVersion: indexVersion)
    }

    /// The vault's property names with their types, read once for each version of the index and of the types given: the names
    /// change only when a note is indexed again, and reading them all takes longer than a keystroke's frame in a large vault.
    private func cachedPropertySummaries() async -> [PropertySummary] {
        let key = suggestionCacheKey, typesVersion = propertyTypesVersion
        if let cached = propertySuggestionCache, cached.key == key, cached.typesVersion == typesVersion { return cached.summaries }
        guard let summaries = try? await vaultProperties() else { return [] } // No answer: no suggestions, nothing kept.
        // The index or a type changed while reading: answer, but keep nothing.
        guard suggestionCacheKey == key, propertyTypesVersion == typesVersion else { return summaries }
        propertySuggestionCache = PropertySuggestionCache(key: key, typesVersion: typesVersion, summaries: summaries)
        return summaries
    }

    /// A property's values for suggestions, read once for each version of the index: reading them takes about 0.1 s in a
    /// vault of 33,000 notes on a Mac, several frames, while filtering them as each key is typed takes well under one.
    private func cachedPropertyValues(of key: String) async -> [PropertyValueCount] {
        let cacheKey = suggestionCacheKey
        let folded = key.lowercased()
        if let cached = propertyValueSuggestionCache, cached.key == cacheKey, let values = cached.valuesByKey[folded] { return values }
        let limit = VaultIndex.maximumPropertyValuesKeptForSuggestions
        guard let values = try? await index?.propertyValues(of: key, matching: "", limit: limit) else { return [] } // No answer: none kept.
        guard suggestionCacheKey == cacheKey else { return values } // The index changed while reading: answer, but keep nothing.
        if propertyValueSuggestionCache?.key != cacheKey {
            propertyValueSuggestionCache = PropertyValueSuggestionCache(key: cacheKey, valuesByKey: [:])
        }
        propertyValueSuggestionCache?.valuesByKey[folded] = values
        return values
    }

    /// The vault's tags for suggestions, read once for each version of the index: matching them in the index took 10 to
    /// 20 ms at each keystroke in a vault of 33,000 notes on a Mac, a frame or more, while filtering them takes well under.
    private func cachedTagCounts() async -> [TagCount] {
        let key = suggestionCacheKey
        if let tagSuggestionCache, tagSuggestionCache.key == key { return tagSuggestionCache.tags }
        let limit = VaultIndex.maximumTagsKeptForSuggestions
        guard let tags = try? await index?.tags(matching: "", limit: limit) else { return [] } // No answer: none kept.
        guard suggestionCacheKey == key else { return tags } // The index changed while reading: answer, but keep nothing.
        tagSuggestionCache = (key, tags)
        return tags
    }

    /// Shows the notes with a tag, nested tags included, in the sidebar's search.
    func searchForTag(_ tag: String) {
        searchQuery = "tag:#" + tag
    }

    /// Adds a tag to the sidebar's search as one more condition, so the notes with every tag added are listed; a search that
    /// has the tag already is left as it is.
    func addTagToSearch(_ tag: String) {
        let term = "tag:#" + tag
        let query = searchQuery.trimmingCharacters(in: .whitespaces)
        guard !query.split(separator: " ").contains(Substring(term)) else { return }
        searchQuery = query.isEmpty ? term : query + " " + term
    }

    /// `searchForTag`, for a tag chosen outside the sidebar: the sidebar with the results comes forward.
    func searchForTagAndShowResults(_ tag: String) {
        searchForTag(tag)
        searchResultsRevealRequest += 1
    }

    /// Shows the notes with a property in the sidebar's search.
    func searchForProperty(_ key: String) {
        let needsQuotes = key.contains(where: { character in ":[]() ".contains(character) }) && !key.contains("\"")
        searchQuery = "[" + (needsQuotes ? "\"\(key)\"" : key) + "]"
    }

    /// Shows the notes whose property `key` holds `value` in the sidebar's search: `[key:value]`, quoted where needed.
    func searchForPropertyValue(_ key: String, value: String) {
        searchQuery = "[" + SearchTermCompletion.quotedIfNeeded(key) + ":" + SearchTermCompletion.quotedIfNeeded(value) + "]"
    }

    /// The values a property takes in the vault with how many notes give each, most used first, for the phone's
    /// list of properties (`VaultPropertyValuesList`).
    func propertyValueTallies(of key: String) async -> [PropertyValueTally] {
        await propertySuggestions.vaultValues(key, "", VaultIndex.maximumPropertyValuesKeptForSuggestions).map { value in
            PropertyValueTally(value: value.value, fileCount: value.fileCount)
        }
    }

    /// Assigns a type in `.obsidian/types.json`, as Obsidian's Properties view does. The open notes read the types again,
    /// so their panels show the new one at once.
    func setPropertyType(_ type: PropertyType, forKey key: String) async {
        guard let store else { return }
        do {
            try await store.setPropertyType(type, forKey: key)
            propertyTypesVersion += 1
            tellOtherWindowsOfPropertySettings()
        } catch { errorMessage.report(error) }
        await loadPropertyTypesOfOpenNotes()
    }

    private func loadPropertyTypesOfOpenNotes() async {
        for session in tabDocuments.values.compactMap(\.markdownSession) { await session.loadDeclaredPropertyTypes() }
    }

    /// The vault's other windows show a property's type and choices too, in panels that are already open.
    private func tellOtherWindowsOfPropertySettings() {
        guard let currentVaultIdentifier else { return }
        for window in processServices.openWindows.all where window !== openWindow && window.openVaultIdentifier() == currentVaultIdentifier {
            window.readPropertySettingsAgain()
        }
    }

    /// Another window on the vault, Obsidian or another device has changed the properties' types, choices or sets.
    func readPropertySettingsAgain() async {
        propertyTypesVersion += 1
        await propertyChoiceBook.reload(from: store)
        await propertySetBook.reload(from: store)
        await loadPropertyTypesOfOpenNotes()
    }

    /// Renames a property in every note that has it, changing only the name where it is
    /// written. Open notes change through their editors, so each can be undone there;
    /// other notes are written only if they did not change since they were read. Notes
    /// that could not be renamed are reported and left as they were. Nothing is renamed while the vault is still being read.
    func renameProperty(_ key: String, to newKey: String) async {
        guard let store, let index else { return } // The vault it was asked for: another may be open when its turn comes.
        await vaultChangesAskedFor.including { await vaultChangesInTurn.inTurn { await planPropertyRename(key, to: newKey, in: store, index: index) } }
    }

    private func planPropertyRename(_ key: String, to newKey: String, in store: VaultStore, index: VaultIndex) async {
        guard self.store === store else { return sayVaultWasLeft(beforeRenaming: key) }
        // Another vault may open meanwhile: this one's folder stays accessible until its last note is written.
        let folderAccess = folderAccess
        defer { withExtendedLifetime(folderAccess) {} }
        let newName = newKey.trimmingCharacters(in: .whitespaces)
        // An alert's buttons cannot be disabled, so an empty name can reach here.
        guard !newName.isEmpty else { errorMessage = "A property needs a name."; return }
        guard newName != key else { return }
        do {
            guard let paths = try await pathsOfNotesToRename(key, in: store, index: index) else { return }
            // Graphite does not quit between two of them: half of the notes would keep the old name.
            await changingSeveralFiles { await renameProperty(key, to: newName, in: paths, of: store) }
        } catch { errorMessage.report(error) }
    }

    private func renameProperty(_ key: String, to newName: String, in paths: [VaultPath], of store: VaultStore) async {
        var renamedPaths: [VaultPath] = []
        var unchangedNotes: [(path: VaultPath, reason: String)] = []
        for path in paths {
            do {
                // Another vault may have opened meanwhile: its open note of the same path is another note, and this
                // vault's notes, saved before they closed, are then written in their files.
                if self.store === store, let session = openNoteTakingChanges(at: path)
                    ?? openNotesOfEveryWindow(at: path).first(where: { note in !note.hasExternalConflict }) {
                    guard let edit = try PropertyRenaming.edit(renaming: key, to: newName, in: session.text, selection: session.selection) else { continue }
                    session.apply(edit)
                    // An editor applies the edit on its next update and autosaves it like
                    // typing; without one, the text has already changed.
                    try await saveChange(in: session)
                } else {
                    let snapshot = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
                    // Decoded and written back as a note is, keeping a byte order mark the file has.
                    guard let decoded = NoteTextEncoding.decode(snapshot.data) else { throw NoteTextEncoding.unreadableText(of: "It", snapshot.data) }
                    guard let edit = try PropertyRenaming.edit(renaming: key, to: newName, in: decoded.text) else { continue }
                    let renamedText = (decoded.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
                    _ = try await store.save(NoteTextEncoding.encode(renamedText, hasByteOrderMark: decoded.hasByteOrderMark), at: path,
                                             expecting: .revision(snapshot.revision))
                    // One opened since, whose tab read it before, goes on with the new name.
                    if self.store === store { await openNotesOfEveryWindow(at: path).first?.takeInWriteMadeByGraphite() }
                }
                renamedPaths.append(path)
            } catch {
                unchangedNotes.append((path, error.localizedDescription))
            }
        }
        var problems: [String] = []
        if !unchangedNotes.isEmpty {
            let listed = unchangedNotes.prefix(5).map { note in "“\(note.path.stem)”: \(note.reason)" }.joined(separator: "\n")
            let more = unchangedNotes.count > 5 ? "\nand \(unchangedNotes.count - 5) more." : ""
            problems.append("“\(key)” was renamed in \(Self.noteCount(renamedPaths.count)), but not in \(Self.noteCount(unchangedNotes.count)):\n" + listed + more)
        }
        if !renamedPaths.isEmpty {
            if self.store === store { refreshIndex(for: renamedPaths) }
            problems += await moveSettings(ofProperty: key, to: newName, in: store).map { reason in
                "“\(key)” was renamed in the notes, but “\(newName)” does not have all its settings: \(reason)"
            }
        }
        if !problems.isEmpty { errorMessage = problems.joined(separator: "\n\n") }
    }

    /// The renamed property's type, and its choices, with their colours and order, as when one note's property is renamed. A
    /// file that cannot be written leaves the other to be, and the notes renamed as they are.
    /// - Returns: Why a file was not written.
    private func moveSettings(ofProperty key: String, to newName: String, in store: VaultStore) async -> [String] {
        var reasons: [String] = []
        do {
            try await store.movePropertyType(from: key, to: newName)
            propertyTypesVersion += 1
        } catch { reasons.append(error.messageForPerson) }
        do {
            if self.store === store {
                try await propertyChoiceBook.copyChoices(from: key, to: newName, in: store)
            } else {
                try await store.updatePropertyChoices { written in written.copyChoices(from: key, to: newName) }
            }
        } catch { reasons.append(error.messageForPerson) }
        tellOtherWindowsOfPropertySettings()
        return reasons
    }

    /// Every note with the property `key`, once what is open is saved and the index has read it; nil when they cannot all be
    /// found, which is said.
    private func pathsOfNotesToRename(_ key: String, in store: VaultStore, index: VaultIndex) async throws -> [VaultPath]? {
        let unsavedDocuments = try await saveOpenDocuments(beforeChanging: [])
        await saveDocumentsOfOtherWindows()
        // The notes are found through the index: one it has not read would keep the old name, and nobody would hear of it.
        let isIndexComplete = await isIndexCompleteAfterRunningScan()
        guard self.store === store else {
            sayVaultWasLeft(beforeRenaming: key)
            return nil
        }
        guard isIndexComplete else {
            errorMessage = "Graphite is still reading the vault, so “\(key)” cannot be renamed in every note yet. Try again when reading has finished."
            return nil
        }
        await vaultChangesInTurn.indexRefreshFollowingMoves?.value // Notes just moved would be looked for at their old places.
        // It reads a saved note a moment later, which is too late for a property just typed.
        let openNotePaths = openNotesOfEveryWindow(in: store)
        if !openNotePaths.isEmpty { try await index.refresh(paths: openNotePaths, root: store.root) }
        let paths = try await index.paths(withPropertyKey: key)
        // One that cannot be saved keeps its property's old name, in its file or in what was typed.
        let notesWithProperty = Set(paths)
        try Self.refuseChange(heldUpBy: unsavedDocuments.filter { unsaved in
            guard let note = unsaved.document.markdownSession else { return false }
            return notesWithProperty.contains(unsaved.path) || PropertyRenaming.hasProperty(key, in: note.text)
        })
        return paths
    }

    private func sayVaultWasLeft(beforeRenaming key: String) {
        errorMessage = "“\(key)” was not renamed, because its vault is no longer open here."
    }

    /// The notes of the vault open in any window.
    private func openNotesOfEveryWindow(in store: VaultStore) -> [VaultPath] {
        let notes = processServices.openNotes.sessions(inFolder: store.root)
        return Array(Set(notes.compactMap { note in Self.vaultPath(for: note.vaultRoot.appendingPathComponent(note.path.rawValue), root: store.root) }))
    }

    private static func noteCount(_ count: Int) -> String { count == 1 ? "1 note" : "\(count) notes" }
}

extension WorkspaceModel {
    /// The vault's choices for the Properties panel; nil while no vault is open.
    var propertyChoiceAccess: PropertyChoiceAccess? {
        guard let store else { return nil }
        let book = propertyChoiceBook
        return PropertyChoiceAccess(
            choices: { key in book.choices(forKey: key, in: store) },
            save: { [weak self] key, set in
                do {
                    try await book.save(set, forKey: key, in: store)
                    self?.tellOtherWindowsOfPropertySettings()
                } catch { self?.errorMessage.report(error) }
            },
            change: { [weak self] key, change in
                do {
                    try await book.change(choicesForKey: key, in: store, by: change)
                    self?.tellOtherWindowsOfPropertySettings()
                } catch { self?.errorMessage.report(error) }
            },
            copy: { [weak self] oldName, newName in
                do {
                    try await book.copyChoices(from: oldName, to: newName, in: store)
                    self?.tellOtherWindowsOfPropertySettings()
                } catch { self?.errorMessage.report(error) }
            },
            reload: { await book.reload(from: store) })
    }
}
