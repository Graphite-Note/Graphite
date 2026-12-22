/**
 * File: MathSnippetLibrary.swift
 * ------------------------------
 * Layer: UI
 * Description: The open vault's math snippets: read when a note is first edited, read again when their files change, and
 *              changed from Settings.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import Observation
import GraphiteApple
import GraphiteCore

/// The snippets and settings of LaTeX Suite that a window's vault holds (`MathSnippetVaultFiles`),
/// ready for the editor. Nothing is read before `prepare()`, which the editor calls only
/// while the Math Snippets core plugin is on.
@MainActor @Observable
final class MathSnippetLibrary {
    /// What was read, and what the editor types with.
    struct Contents {
        let files: MathSnippetVaultFiles
        let collection: MathSnippetCollection
        let engine: MathSnippetEngine
        fileprivate let runner: MathSnippetFunctionRunner

        fileprivate init(files: MathSnippetVaultFiles, collection: MathSnippetCollection, runner: MathSnippetFunctionRunner) {
            self.files = files
            self.collection = collection
            self.runner = runner
            engine = MathSnippetEngine(collection: collection, settings: files.settings)
        }
    }

    private(set) var contents: Contents?
    /// Why the settings could not be read or written, for the settings page.
    private(set) var failureMessage: String?
    /// The snippets that were left out, then the functions that failed since.
    private(set) var problems: [MathSnippetProblem] = []
    /// Whether the snippets are off for a moment, by the command; on again at the next launch.
    var isPaused = false

    @ObservationIgnored private let store: () -> VaultStore?
    @ObservationIgnored private let defaults: () throws -> MathSnippetDefaults
    @ObservationIgnored private weak var readStore: VaultStore?
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Changes being written, during which the file still says something older.
    @ObservationIgnored private var unsavedChangeCount = 0

    /// - Parameter store: The open vault's files, nil without one.
    init(store: @escaping () -> VaultStore?, defaults: @escaping () throws -> MathSnippetDefaults = MathSnippetResources.defaults) {
        self.store = store
        self.defaults = defaults
    }

    /// What the editor asks at each key; nil until the snippets are read, and while they are paused.
    /// Another vault's snippets, kept until the next reading, are not this one's.
    var engine: MathSnippetEngine? { isPaused || readStore !== store() ? nil : contents?.engine }

    /// Whether a JavaScript context exists, which the first function snippet makes.
    var hasJavaScriptContext: Bool { contents?.runner.hasContext == true }

    func runFunction(_ reference: MathSnippetCodeReference, _ input: MathSnippetFunctionInput) -> MathSnippetFunctionResult {
        contents?.runner.run(reference, input) ?? .declined
    }

    // MARK: Reading

    /// Reads the snippets when they are not read yet, or when their files changed since. The
    /// editor calls it as a note takes the keyboard.
    func prepare() {
        guard reading == nil, unsavedChangeCount == 0 else { return }
        reading = Task { [weak self] in
            await self?.readIfChanged()
            self?.reading = nil
        }
    }

    /// Waits for the reading under way, for the settings page and tests.
    func readNow() async {
        prepare()
        await reading?.value
    }

    /// Forgets everything, as when the core plugin is turned off.
    func close() {
        reading?.cancel()
        reading = nil
        contents = nil
        readStore = nil
        problems = []
        failureMessage = nil
        isPaused = false
    }

    private func readIfChanged() async {
        guard let store = store() else { return }
        if let contents, readStore === store,
           await store.mathSnippetFileStamps(at: contents.files.watchedPaths) == contents.files.stamps { return }
        do {
            let defaults = try defaults()
            let files = try await store.mathSnippetFiles(defaults: defaults)
            // Two hundred snippets take several milliseconds to read, which typing must not wait for.
            let collection = await Task.detached(priority: .userInitiated) {
                MathSnippetCollection(snippetSources: files.snippetSources, variableSources: files.variableSources)
            }.value
            guard !Task.isCancelled, store === self.store() else { return }
            // A change made in Settings meanwhile is newer than what was read.
            guard unsavedChangeCount == 0 else { return }
            readStore = store
            take(files, collection)
        } catch {
            guard !Task.isCancelled else { return }
            failureMessage = Self.message(for: error) ?? "This vault's snippets could not be read. Their file is left as it is."
        }
    }

    private func take(_ files: MathSnippetVaultFiles, _ collection: MathSnippetCollection) {
        let runner = MathSnippetFunctionRunner(collection: collection, macroNames: MathSnippetResources.macroNames) { [weak self] problem in
            self?.problems.append(problem)
        }
        contents = Contents(files: files, collection: collection, runner: runner)
        problems = files.problems + collection.problems
        failureMessage = nil
    }

    private static func message(for error: any Error) -> String? { (error as? LocalizedError)?.errorDescription }

    // MARK: Changing the settings

    /// Changes the settings at once and writes what changed into the vault's data.json, which
    /// is made when the vault has none.
    func change(_ change: (inout MathSnippetSettings) -> Void) async {
        guard let store = store(), let previous = contents else { return }
        var settings = previous.files.settings
        change(&settings)
        guard settings != previous.files.settings else { return }
        contents = Contents(files: previous.files.with(settings), collection: previous.collection, runner: previous.runner)
        unsavedChangeCount += 1
        do {
            try await store.saveMathSnippetSettings(settings, changedFrom: previous.files.settings)
            failureMessage = nil
        } catch {
            readStore = nil
            failureMessage = Self.message(for: error) ?? "The snippet settings could not be saved. Try again."
        }
        unsavedChangeCount -= 1
        // The snippets themselves, or where they are read from, may be what changed.
        if unsavedChangeCount == 0 { await readNow() }
    }

    /// Whether Obsidian's list turns LaTeX Suite on in the open vault; false when the list cannot be read.
    func usesLaTeXSuiteInObsidian() async -> Bool {
        guard let store = store() else { return false }
        return (try? await store.usesLaTeXSuiteInObsidian()) ?? false // An unreadable list only leaves the notice out.
    }
}

/// LaTeX Suite's default snippets and the names of LaTeX's commands, from the app's resources
/// (MIT licence, `LaTeXSuite/LICENSE.txt`).
enum MathSnippetResources {
    private static func text(of name: String) throws -> String {
        guard let folder = Bundle.module.url(forResource: "CommunityPluginRuntime", withExtension: nil) else { throw CocoaError(.fileNoSuchFile) }
        return try String(contentsOf: folder.appendingPathComponent("LaTeXSuite/" + name), encoding: .utf8)
    }

    static func defaults() throws -> MathSnippetDefaults {
        MathSnippetDefaults(snippets: try text(of: "default-snippets.js"), variables: try text(of: "default-snippet-variables.js"))
    }

    static func macroNames() -> [String] {
        let names = (try? text(of: "macro-names.txt")) ?? "" // Without the list a function that asks for every command finds none.
        return names.split(separator: "\n").map(String.init)
    }
}
