/**
 * File: CheckBaseline.swift
 * -------------------------
 * Layer: Command Line
 * Description: What was wrong with files before an edit, kept on disk without any of their text, to tell the problems
 *              the edit introduced.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CryptoKit
import Foundation
import GraphiteCore

/// A problem as it is recognized again after an edit moved it to another line.
struct ProblemFingerprint: Codable, Hashable, Sendable {
    let rule: VaultDiagnosticRule
    let subject: String

    init(_ diagnostic: VaultDiagnostic) {
        rule = diagnostic.rule
        subject = diagnostic.problem.subject
    }
}

/// A folder with one small file for each vault file whose problems were noted before an edit. Two commands at once write
/// different files, or the same one, where the first to come is kept.
struct CheckBaseline: Sendable {
    /// Raised when the stored form changes; a file of another version is refused, not guessed at.
    static let schemaVersion = 1

    enum Failure: Error, Equatable {
        case unreadable(location: URL)
        case cannotWrite(location: URL, reason: String)
    }

    private struct Record: Codable {
        struct Entry: Codable {
            let problem: ProblemFingerprint
            let count: Int
        }

        let schemaVersion: Int
        let file: String
        let entries: [Entry]
    }

    let directory: URL

    /// Notes the problems of a file, unless they were noted before: a baseline is the state before the first edit, so a
    /// problem stays new until it is gone.
    func save(_ diagnostics: [VaultDiagnostic], ofFileAt fileLocation: URL) throws(Failure) {
        let counts = Dictionary(diagnostics.map { diagnostic in (ProblemFingerprint(diagnostic), 1) }, uniquingKeysWith: +)
        let entries = counts.map { problem, count in Record.Entry(problem: problem, count: count) }
            .sorted { firstEntry, secondEntry in
                (firstEntry.problem.rule.rawValue, firstEntry.problem.subject) < (secondEntry.problem.rule.rawValue, secondEntry.problem.subject)
            }
        let location = recordLocation(ofFileAt: fileLocation)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let record = Record(schemaVersion: Self.schemaVersion, file: fileLocation.path(percentEncoded: false), entries: entries)
            try JSONEncoder().encode(record).write(to: location, options: [.withoutOverwriting])
        } catch CocoaError.fileWriteFileExists {
            return
        } catch {
            throw .cannotWrite(location: location, reason: error.localizedDescription)
        }
    }

    /// How often each problem was in a file before the edit; nil when nothing was noted for the file.
    func problemCounts(ofFileAt fileLocation: URL) throws(Failure) -> [ProblemFingerprint: Int]? {
        let location = recordLocation(ofFileAt: fileLocation)
        let data: Data
        do { data = try Data(contentsOf: location) } catch CocoaError.fileReadNoSuchFile { return nil } catch { throw .unreadable(location: location) }
        let record: Record
        do { record = try JSONDecoder().decode(Record.self, from: data) } catch { throw .unreadable(location: location) }
        guard record.schemaVersion == Self.schemaVersion else { throw .unreadable(location: location) }
        return Dictionary(record.entries.map { entry in (entry.problem, entry.count) }, uniquingKeysWith: +)
    }

    private func recordLocation(ofFileAt fileLocation: URL) -> URL {
        let digest = SHA256.hash(data: Data(fileLocation.path(percentEncoded: false).precomposedStringWithCanonicalMapping.utf8))
        return directory.appending(path: digest.map { byte in String(format: "%02x", byte) }.joined() + ".json")
    }
}
