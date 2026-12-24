/**
 * File: AskGraphiteShortcut.swift
 * -------------------------------
 * Layer: UI
 * Description: Answers a question from the vault last opened, for Siri and Shortcuts, without Graphite's windows.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// What the Ask Graphite shortcut does. It reads the vault's index as it was last kept and nothing else: no note is read, no
/// scan starts, and nothing is written.
public enum AskGraphiteShortcut {
    public enum Failure: Error, Equatable, Sendable {
        case turnedOff
        case noVault
        case vaultUnreachable(reason: String)
        /// The vault has no index on this device yet, or it cannot be read.
        case notIndexed(vaultName: String)

        public var message: String {
            switch self {
            case .turnedOff: "Turn on Ask Graphite in Graphite's Settings › Core Plugins to ask about your notes."
            case .noVault: "Open a vault in Graphite first, then try again."
            case .vaultUnreachable(let reason): reason
            case .notIndexed(let vaultName): "Open the vault “\(vaultName)” in Graphite once, so it can read your notes, then try again."
            }
        }
    }

    /// An answer as the system says and shows it.
    public struct Outcome: Equatable, Sendable {
        public struct Source: Equatable, Hashable, Sendable {
            public let noteName: String
            /// The line of the note that says it.
            public let excerpt: String
            /// Opens the note in Graphite.
            public let link: URL?
        }

        public let spokenAnswer: String
        public let sources: [Source]
    }

    /// Sources shown beside an answer.
    static let maximumSourceCount = 3

    @MainActor
    public static func answer(_ question: String, in processServices: ProcessServices) async throws -> Outcome {
        guard CorePluginSwitches(storedIn: processServices.defaults).isEnabled(.askGraphite) else { throw Failure.turnedOff }
        guard let vault = LastOpenedVault.vault(in: processServices.defaults) else { throw Failure.noVault }
        let folderAccess: FolderAccess
        do {
            folderAccess = try await LastOpenedVault.accessFolder(of: vault)
        } catch let unreachable as LastOpenedVault.Unreachable {
            throw Failure.vaultUnreachable(reason: unreachable.reason)
        }
        guard let lease = try? await processServices.vaultIndexes.lease(forVault: vault.id, root: folderAccess.root) else { // Said as a missing index.
            throw Failure.notIndexed(vaultName: vault.name)
        }
        defer { lease.end() }
        guard (try? await lease.index.hasFinishedAScan()) == true else { throw Failure.notIndexed(vaultName: vault.name) } // Unreadable: the same.
        let answerer = VaultAnswerer(notes: lease.index.answerNotes, model: processServices.answerModel, languages: .system)
        guard let answer = try? await answerer.answer(question, now: WallClock.currentDate(), calendar: .current) else { // Unreadable: the same.
            throw Failure.notIndexed(vaultName: vault.name)
        }
        return outcome(of: answer, to: question, inVaultNamed: vault.name)
    }

    static func outcome(of answer: VaultAnswer, to question: String, inVaultNamed vaultName: String) -> Outcome {
        let wantedText = if case .answered(let text, _) = answer { question + " " + text } else { question }
        return Outcome(spokenAnswer: AskGraphiteWording.spoken(answer, to: question),
                       sources: AskGraphiteWording.passages(of: answer).prefix(maximumSourceCount).map { passage in
            Outcome.Source(noteName: passage.path.stem, excerpt: passage.readableExcerpt(sharingWordsWith: wantedText),
                           link: URL(string: VaultURI.openingLink(to: passage.path, inVaultNamed: vaultName)))
        })
    }
}
