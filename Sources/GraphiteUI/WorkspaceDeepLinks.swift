/**
 * File: WorkspaceDeepLinks.swift
 * ------------------------------
 * Layer: UI
 * Description: `graphite://` links from other apps, with Obsidian's actions (see `VaultURI`), and files other apps open.
 *
 * Authors: Bahey Shalash
 * Version: 0.15
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// Why the text a link brings was not put under the heading it names.
private enum LinkedTextFailure: LocalizedError {
    case noteMissing(noteName: String, heading: String)
    case headingMissing(noteName: String, heading: String)

    var errorDescription: String? {
        switch self {
        case .noteMissing(let noteName, let heading): "“\(noteName)” is not in this vault, so the link’s text was not put under “\(heading)”."
        case .headingMissing(let noteName, let heading): "“\(noteName)” has no heading “\(heading)”, so the link’s text was not added."
        }
    }
}

/// `graphite://` links from other apps, with Obsidian's actions (see `VaultURI`).
extension WorkspaceModel {
    func handle(_ url: URL) async {
        if await followInWindowWithItsVault(url) { return }
        // A file another app opened in Graphite, which arrives the way a link does.
        if url.isFileURL { return await importOpenedFile(url) }
        guard let link = VaultURI(url: url) else {
            errorMessage = "Graphite can't open this link: \(url.absoluteString)"
            return
        }
        // The guide is a vault of its own, opened with or without a vault open.
        if case .guide(let file, let freshCopy) = link.action { return await openGuideVault(at: file, freshCopy: freshCopy) }
        if case .open(_, let path?) = link.action {
            if let vaultPath = await vaultPathShowingFileSystemPath(path), await open(vaultPath) != nil { linkedFileShowRequest += 1 }
            return
        }
        // `new?path=`: the note's full path decides the vault and the note, as for `open`.
        if case .new(_, _, let path?, let content, let opensNote, let mode, let options) = link.action {
            if let vaultPath = await vaultPathShowingFileSystemPath(path) {
                await createNoteFromLink(name: nil, file: vaultPath.rawValue, isWholePath: true, content: content, opensNote: opensNote, mode: mode,
                                         options: options)
            }
            return
        }
        if let vaultName = link.vault, !isCurrentVault(named: vaultName), await !openVaultOfLink(named: vaultName) { return }
        guard store != nil else {
            errorMessage = "Open a vault first, then try the link again."
            return
        }
        switch link.action {
        case .open(let file, _):
            // Shown on a phone even when it is the file already selected in the list, whose selection does not change.
            if let file, await openLinkedFile(file) != nil { linkedFileShowRequest += 1 }
        case .search(let query):
            searchQuery = query
            searchFocusRequest += 1
        case .new(let name, let file, _, let content, let opensNote, let mode, let options):
            await createNoteFromLink(name: name, file: file, content: content, opensNote: opensNote, mode: mode, options: options)
        case .daily:
            await openDailyNote()
        case .dailyText(let content, let opensNote, let isAtStart, let options):
            await addToDailyNoteFromLink(content, opensNote: opensNote, isAtStart: isAtStart, options: options)
        case .read(let file):
            let openedPath = await openLinkedFile(file)
            guard preferences.isEnabled(.readAloud) else {
                errorMessage = "Read Aloud is turned off. Turn it on in \(SettingsDevice.corePluginsPath)."
                return
            }
            // Only the file the link named is read, never the note that happened to be open.
            guard let openedPath else { return }
            await startReadingAloud(openedPath, resumeLocation: nil)
        case .guide:
            break
        case .plugin(let action, let parameters):
            if !(await pluginsActingHere().openPluginLink(action: action, parameters: parameters)) {
                errorMessage = "No community plugin in this vault opens “\(action)” links."
            }
        }
    }

    /// Obsidian's "Copy Obsidian URL": a link that opens this file from any app.
    /// The link names the vault by its folder's name, as Obsidian's do, unless another known
    /// vault has the same name; then it names the vault by its identifier, which only this
    /// vault has.
    func openingLink(to path: VaultPath) -> String {
        let sharesNameWithAnotherVault = vaultLibrary.vaults.contains { vault in vault.name == title && vault.id != currentVaultIdentifier }
        let vaultReference = sharesNameWithAnotherVault ? (currentVaultIdentifier?.uuidString ?? title) : title
        return VaultURI.openingLink(to: path, inVaultNamed: vaultReference)
    }

    // MARK: Private

    /// Whether a link's vault is the one that is open: its identifier, or its name, which the
    /// open vault answers to before another vault of the same name.
    func isCurrentVault(named name: String) -> Bool {
        guard let currentVaultIdentifier else { return false }
        if currentVaultIdentifier.uuidString.caseInsensitiveCompare(name) == .orderedSame || title == name { return true }
        return knownVault(named: name)?.id == currentVaultIdentifier
    }

    /// The vault a link names: by identifier, then by its folder's name, then ignoring capitals.
    private func knownVault(named name: String) -> KnownVault? {
        let vaults = vaultLibrary.vaults
        return vaults.first { vault in vault.id.uuidString.caseInsensitiveCompare(name) == .orderedSame }
            ?? vaults.first { vault in vault.name == name }
            ?? vaults.first { vault in vault.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Opens a note given as `file=`, resolved as a link from the vault's top: a name, a
    /// path, with a heading or block. It is never created, unlike following a link. Returns
    /// the file the link opened, now shown in a tab on either side, or nil when it opened nothing.
    @discardableResult
    func openLinkedFile(_ file: String) async -> VaultPath? {
        guard index != nil, let topLevelSource = try? VaultPath("Link.md") else { return nil }
        let (target, isWiki) = linkTarget(ofLinkedFile: file, from: topLevelSource)
        do {
            let matches = try await files(ofLinkTarget: target, from: topLevelSource, isWiki: isWiki)
            guard !matches.isEmpty else {
                errorMessage = "No file in “\(title)” matches “\(WikiLinkResolver.pathPart(file))”."
                return nil
            }
            let linkedPath = await resolveLink(target, from: topLevelSource, isWiki: isWiki)
            await follow(target, from: topLevelSource, isWiki: isWiki)
            // A file already open on the other side is shown there without taking focus.
            if let linkedPath, layout.tabID(showing: linkedPath) != nil { return linkedPath }
        } catch is CancellationError {
        } catch { errorMessage.report(error) }
        return nil
    }

    /// The files a link's target reaches. A link that starts Graphite may arrive before the vault is read: it looks again
    /// each time the scan has read more, until the scan ends or a person would no longer wait.
    private func files(ofLinkTarget target: String, from source: VaultPath, isWiki: Bool) async throws -> [VaultPath] {
        guard let index else { return [] }
        var isIndexComplete = hasCompletedIndexScan
        var matches = try await index.resolve(target, from: source, isWiki: isWiki)
        let deadline = clock.now + Self.longestWaitForLinkedFile
        while matches.isEmpty && !isIndexComplete && clock.now < deadline {
            await indexScanAdvance(atMost: deadline - clock.now)
            try Task.checkCancellation()
            isIndexComplete = hasCompletedIndexScan
            matches = try await index.resolve(target, from: source, isWiki: isWiki)
        }
        return matches
    }

    /// `file=` as a link's target. Copy Graphite URL writes a whole path there, whose folder or name may hold a `#`
    /// (`C#/Topic`, or `C#/Topic#Heading` with a heading), at which a Wikilink's path ends: the longest part that is a file
    /// of the vault is then the path.
    private func linkTarget(ofLinkedFile file: String, from source: VaultPath) -> (text: String, isWiki: Bool) {
        guard let root = folderAccess?.root else { return (file, true) }
        let pathEnds = [file.endIndex] + file.indices.reversed().filter { position in file[position] == "#" }
        for pathEnd in pathEnds where file[..<pathEnd].contains("#") {
            let target = WikiLinkResolver.markdownTarget(forDecodedPath: String(file[..<pathEnd]))
            guard WikiLinkResolver.existingDirectFile(target: target, source: source, isWiki: false, in: root) != nil else { continue }
            return (target + file[pathEnd...], false)
        }
        return (file, true)
    }

    private static let longestWaitForLinkedFile = Duration.seconds(10)

    /// Waits until the vault's scan reports that it read more files or ended, or until `limit` has passed.
    private func indexScanAdvance(atMost limit: Duration) async {
        guard !hasCompletedIndexScan else { return }
        let (advances, advanced) = AsyncStream.makeStream(of: Void.self)
        withObservationTracking {
            _ = hasCompletedIndexScan
            _ = indexingProgress
        } onChange: {
            advanced.finish()
        }
        let timeLimit = Task { [clock] in
            try? await clock.sleep(for: limit) // Cancelled: the scan advanced first.
            advanced.finish()
        }
        for await _ in advances {}
        timeLimit.cancel()
    }

    /// `open?path=` and `new?path=`: the vault path of a full file system path, inside the
    /// vault that is open or another known vault, which is opened first. Nil, with the reason
    /// shown, when no vault holds it or its vault cannot be opened.
    private func vaultPathShowingFileSystemPath(_ fileSystemPath: String) async -> VaultPath? {
        let standardized = URL(fileURLWithPath: fileSystemPath).standardizedFileURL.resolvingSymlinksInPath().path
        func vaultPath(inside root: String) -> VaultPath? {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            guard standardized.hasPrefix(prefix) else { return nil }
            return try? VaultPath(String(standardized.dropFirst(prefix.count)))
        }
        if let root = folderAccess?.root.standardizedFileURL.resolvingSymlinksInPath().path, let path = vaultPath(inside: root) { return path }
        guard let vault = vaultLibrary.vaults.first(where: { vault in vaultPath(inside: vault.lastKnownPath) != nil }),
              let path = vaultPath(inside: vault.lastKnownPath) else {
            errorMessage = "“\(fileSystemPath)” is not in a vault Graphite knows."
            return nil
        }
        do {
            try await openVault(vault)
            guard currentVaultIdentifier == vault.id else {
                reportLinkNotFollowed(into: vault)
                return nil
            }
            return path
        } catch {
            showVaultSwitchProblem("Graphite couldn't open “\(vault.name)”. " + error.localizedDescription, after: error)
            return nil
        }
    }

    /// Opens the vault a link names. False, with the reason shown, when it is not open afterwards.
    private func openVaultOfLink(named vaultName: String) async -> Bool {
        guard let vault = knownVault(named: vaultName) else {
            errorMessage = "No vault named “\(vaultName)” is in Graphite's vault list. Open its folder once from the vault list, then try the link again."
            return false
        }
        do { try await openVault(vault) } catch {
            showVaultSwitchProblem("Graphite couldn't open “\(vault.name)”. " + error.localizedDescription, after: error)
            return false
        }
        guard currentVaultIdentifier == vault.id else {
            reportLinkNotFollowed(into: vault)
            return false
        }
        return true
    }

    /// A newer choice of vault replaced the switch a link waited for: the link acts in nothing,
    /// above all not in the vault that happens to be open, and what it carried is not lost silently.
    private func reportLinkNotFollowed(into vault: KnownVault) {
        errorMessage = "Another vault was chosen while a link waited for “\(vault.name)” to open, so the link was not followed. Try it again."
    }

    /// - Parameter isWholePath: Whether `file` is the note's place in the vault, not a name to look for.
    private func createNoteFromLink(name: String?, file: String?, isWholePath: Bool = false, content: String, opensNote: Bool,
                                    mode requestedMode: VaultURI.NewNoteMode, options: VaultURI.NoteOptions) async {
        guard let store else { return }
        // A link that names no note changes none, above all not one that is called “Untitled”.
        let mode = name == nil && file == nil ? .unique : requestedMode
        do {
            var path = try placeOfNoteFromLink(name: name, file: file)
            // As in Obsidian, a text for an existing note goes to the note a link of that name opens, in any folder.
            if mode != .unique, !isWholePath, try await !store.fileExists(path), let existingPath = try await noteForAddedText(named: file ?? path.name) {
                path = existingPath
            }
            guard store === self.store else {
                errorMessage = "Another vault was opened while a link waited for “\(path.stem)”, so the link was not followed. Try it again."
                return
            }
            if try await store.fileExists(path) {
                // A link without a text must not empty the note, and the clipboard's goes into none that is there already.
                if mode != .unique, options.usesClipboard || content.isEmpty {
                    if opensNote { await open(path, placement: options.pane.placement) }
                    if options.usesClipboard { tellClipboardWasLeft(outOf: path) }
                    return
                }
                switch mode {
                case .unique:
                    path = try await store.uniquePath(directory: path.parent, stem: path.stem, extension: "md")
                    guard try await makeNoteFromLink(at: path, content: content, opensNote: opensNote, options: options, in: store) else { return }
                case .append: try await add(content, to: path, isAtStart: false, options: options, in: store)
                case .prepend: try await add(content, to: path, isAtStart: true, options: options, in: store)
                case .overwrite: try await replaceText(of: path, in: store, keepingCopy: true) { _ in content }
                }
            } else {
                // The text belongs under a heading of a note the link takes to be there.
                if mode != .unique, let heading = options.heading {
                    throw LinkedTextFailure.noteMissing(noteName: path.stem, heading: heading)
                }
                guard try await makeNoteFromLink(at: path, content: content, opensNote: opensNote, options: options, in: store) else { return }
            }
            refreshIndex(for: [path])
            if opensNote { await open(path, placement: options.pane.placement) }
        } catch is CancellationError {
        } catch { errorMessage.report(error) }
    }

    /// Makes the note a link names. For the clipboard's text it asks first and answers false: nothing is made until the
    /// person agrees, and a note made at `path` meanwhile is left alone, the new one going beside it.
    private func makeNoteFromLink(at path: VaultPath, content: String, opensNote: Bool, options: VaultURI.NoteOptions,
                                  in store: VaultStore) async throws -> Bool {
        guard !options.usesClipboard else {
            askForClipboard(for: path, in: store) { workspace, clipboardText in
                await workspace.createNoteFromLink(name: nil, file: path.rawValue, isWholePath: true, content: clipboardText, opensNote: opensNote,
                                                   mode: .unique, options: VaultURI.NoteOptions(pane: options.pane))
            }
            return false
        }
        try await store.createDirectory(path.parent)
        _ = try await store.save(Data(content.utf8), at: path, expecting: .absent)
        await showInListings(path)
        return true
    }

    /// `daily` with a text or options: today's note, made from its template when there is none, gets the text and opens.
    private func addToDailyNoteFromLink(_ content: String, opensNote: Bool, isAtStart: Bool, options: VaultURI.NoteOptions) async {
        guard let store, let (path, isNew) = await dailyNoteMadeIfMissing(for: WallClock.currentDate()) else { return }
        if isNew, store === self.store { await showInListings(path) }
        if !content.isEmpty, !options.usesClipboard {
            do { try await add(content, to: path, isAtStart: isAtStart, options: options, in: store) } catch is CancellationError {
            } catch { errorMessage.report(error) }
        }
        // The next link may have opened another vault meanwhile, whose note of that day is not the one meant.
        guard store === self.store else { return }
        refreshIndex(for: [path])
        // The note opens also when the text could not be added, so it can be put there by hand.
        if opensNote { await open(path, placement: options.pane.placement) }
        if options.usesClipboard, !isNew { tellClipboardWasLeft(outOf: path) }
        guard options.usesClipboard, isNew, store === self.store else { return }
        askForClipboard(for: path, in: store) { workspace, clipboardText in
            guard !clipboardText.isEmpty else { return }
            do {
                try await workspace.add(clipboardText, to: path, isAtStart: isAtStart, options: options, in: store)
                workspace.refreshIndex(for: [path])
            } catch { workspace.errorMessage.report(error) }
        }
    }

    /// Adds a link's text to a note that is there. When a closed note changed between its reading and its writing, as when
    /// two links come at once, the text is added to what the note has by then: the second link's text was lost.
    private func add(_ content: String, to path: VaultPath, isAtStart: Bool, options: VaultURI.NoteOptions, in store: VaultStore) async throws {
        let maximumAttempts = 5
        for attemptsLeft in (0..<maximumAttempts).reversed() {
            let isOpen = openNoteTakingChanges(at: path) != nil
            do {
                return try await replaceText(of: path, in: store, keepingCopy: false) { existing in
                    guard let changed = VaultURI.adding(content, to: existing, atStart: isAtStart, options: options) else {
                        throw LinkedTextFailure.headingMissing(noteName: path.stem, heading: options.heading ?? "")
                    }
                    return changed
                }
            } catch GraphiteError.conflict where attemptsLeft > 0 && !isOpen { continue } // An open note has the text in its editor.
        }
    }

    /// Where a link's note is made when the vault has none it means.
    private func placeOfNoteFromLink(name: String?, file: String?) throws -> VaultPath {
        guard let file else {
            let noteName = name ?? "Untitled"
            if let problem = FileNameRules.problem(with: noteName, isNote: true) { throw GraphiteError.unavailable(problem) }
            return try newFileDirectory(nil).appending(noteName + ".md")
        }
        let path = try VaultPath(file.lowercased().hasSuffix(".md") ? file : file + ".md")
        if let problem = FileNameRules.problem(with: path.stem, isNote: true) { throw GraphiteError.unavailable(problem) }
        return path
    }

    /// The note of that name that is in the vault already, which a link's text is added to. An alias does not count: the
    /// link names a file. In a vault not read yet it waits for the scan: a second note was made beside the one meant.
    private func noteForAddedText(named written: String) async throws -> VaultPath? {
        guard let topLevelSource = try? VaultPath("Link.md") else { return nil }
        let matches: [VaultPath]
        do {
            matches = try await files(ofLinkTarget: written, from: topLevelSource, isWiki: true)
        } catch let error as CancellationError { throw error } catch { return nil } // Not known: a note is made, as without one.
        let name = (written as NSString).lastPathComponent
        return matches.first { match in
            DocumentKind(path: match) == .markdown && [match.name, match.stem].contains { matchName in matchName.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    /// Changes a note's text through its editor when it is open, so it can be undone, and
    /// otherwise in the file if it has not changed since it was read.
    private func replaceText(of path: VaultPath, in store: VaultStore, keepingCopy: Bool, _ change: (String) throws -> String) async throws {
        if store === self.store, let session = openNoteTakingChanges(at: path) {
            if keepingCopy, let fileRecovery { _ = try? fileRecovery.takeSnapshot(of: session.text, for: path, minimumInterval: 0) }
            let changed = try change(session.text)
            session.apply(MarkdownTextEdit(range: NSRange(location: 0, length: (session.text as NSString).length), replacement: changed,
                                           selectionAfter: NSRange(location: (changed as NSString).length, length: 0)))
            try await saveChange(in: session)
            return
        }
        let snapshot = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
        guard let existing = NoteTextEncoding.decode(snapshot.data) else { throw GraphiteError.invalidFile("“\(path.name)” is not UTF-8 text.") }
        if keepingCopy {
            // A closed note has no Undo: without a copy of its text it stays.
            guard let fileRecovery, existing.text.utf8.count <= FileRecoveryStore.maximumSnapshotBytes else {
                throw FileRecoveryRestoreError.linkReplacesTextThatCannotBeKept(noteName: path.name)
            }
            try fileRecovery.takeSnapshot(of: existing.text, for: path, minimumInterval: 0)
        }
        _ = try await store.save(NoteTextEncoding.encode(try change(existing.text), hasByteOrderMark: existing.hasByteOrderMark), at: path,
                                 expecting: .revision(snapshot.revision))
    }
}

private extension VaultURI.Pane {
    var placement: TabPlacement {
        switch self {
        case .current: .currentTab
        case .tab: .newTab
        case .split: .otherGroup
        case .window: .newWindow
        }
    }
}
