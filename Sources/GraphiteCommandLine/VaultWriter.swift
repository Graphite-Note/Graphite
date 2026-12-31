/**
 * File: VaultWriter.swift
 * -----------------------
 * Layer: Command Line
 * Description: What every command that writes shares: the vault's lock, the check that a file is still the one the
 *              caller saw, and the cache folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CryptoKit
import Foundation
import GraphiteCore

/// The command's own folder for indexes and locks, apart from the app's. Everything in it can be deleted at any time.
struct CommandCache: Sendable {
    let directory: URL

    static func standard() -> CommandCache {
        CommandCache(directory: URL.cachesDirectory.appending(path: "graphite-command-line", directoryHint: .isDirectory))
    }

    func indexLocation(of root: URL) -> URL { directory.appending(path: name(of: root) + ".sqlite") }
    func lockLocation(of root: URL) -> URL { directory.appending(path: name(of: root) + ".lock") }

    private func name(of root: URL) -> String {
        // Every path that leads to the vault names the same lock.
        let path = root.resolvingSymlinksInPath().path(percentEncoded: false)
        return SHA256.hash(data: Data(path.utf8)).map { byte in String(format: "%02x", byte) }.joined()
    }
}

/// Held while a command changes a vault, so two commands never work from each other's half-made changes. The system lets it go
/// when the process ends, however it ends.
final class VaultLock: Sendable {
    private let descriptor: Int32

    private init(descriptor: Int32) { self.descriptor = descriptor }

    deinit { close(descriptor) }

    static func acquire(for root: URL, tool: CommandLineTool) async throws(CommandFailure) -> VaultLock {
        let location = tool.cache.lockLocation(of: root)
        do {
            try FileManager.default.createDirectory(at: tool.cache.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            throw CommandFailure("The cache folder \(tool.cache.directory.path(percentEncoded: false)) cannot be made: \(error.localizedDescription)")
        }
        let descriptor = open(location.path(percentEncoded: false), O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw CommandFailure("The lock \(location.path(percentEncoded: false)) cannot be opened: \(String(cString: strerror(errno)))")
        }
        let lock = VaultLock(descriptor: descriptor)
        // The closure keeps the lock's file open for as long as the thread waits.
        guard let isLocked = await AccessDeadline.answer(of: { flock(lock.descriptor, LOCK_EX) == 0 }, before: tool.accessDeadline) else {
            throw CommandFailure("Another graphite command is changing this vault. Nothing was changed.")
        }
        guard isLocked else { throw CommandFailure("The vault cannot be locked for a change. Nothing was changed.") }
        return lock
    }
}

/// The options every command that writes takes.
struct WriteOptions: Sendable {
    static let declarations = [
        CommandOption("--dry-run", nil, "Say what would change, and change nothing"),
        CommandOption("--expect-hash", .text, "Refuse when the file is not the one with this hash"),
        CommandOption("--json", nil, "Print one JSON object"),
        CommandOption("--vault", .folder, "The vault, when no folder above the file holds .obsidian")
    ]
    static let usage = """
          --dry-run                   Say what would change, and change nothing.
          --expect-hash <SHA-256>     Refuse when the file is not the one with this hash (shasum -a 256 <file>).
          --json                      Print one JSON object (schemaVersion \(ChangeOutput.schemaVersion)).
          --vault <folder>            The vault, when no folder above the file holds .obsidian.
        """

    let isDryRun: Bool
    let expectedHash: String?
    let vault: URL?
    let printsJSON: Bool

    init(_ arguments: CommandArguments, tool: CommandLineTool) throws(CommandFailure) {
        isDryRun = arguments.has("--dry-run")
        printsJSON = arguments.has("--json")
        vault = arguments.value(of: "--vault").map(tool.location(ofArgument:))
        expectedHash = arguments.value(of: "--expect-hash")?.lowercased()
        if let expectedHash {
            guard expectedHash.count == 64, expectedHash.allSatisfy(\.isHexDigit) else {
                throw CommandFailure("--expect-hash takes a SHA-256 hash: 64 hexadecimal digits.")
            }
        }
    }
}

/// What a command that writes prints: lines of text, or the same facts as JSON.
struct ChangeOutput {
    /// Raised when a field of the JSON changes its meaning or goes.
    static let schemaVersion = 1

    static func result(_ document: some Encodable, text: [String], options: WriteOptions, exitCode: ExitCode) throws -> CommandLineTool.Result {
        let output = options.printsJSON ? try CommandJSON.line(document) : text.joined(separator: "\n") + "\n"
        return CommandLineTool.Result(output: output, exitCode: exitCode)
    }
}

extension OpenVault {
    /// The path of a file a command will change, which has to be in the vault, here, and still what the caller saw.
    ///
    /// - Returns: The path with the revision its content has now.
    func revisionForWriting(_ location: URL, options: WriteOptions,
                            access: VaultFileAccess) throws(CommandFailure) -> (path: VaultPath, revision: FileRevision) {
        let path = try existingPath(of: location, access: access)
        let revision: FileRevision
        do { revision = try FileRevision.read(location) } catch { throw CommandFailure("\(path.rawValue) cannot be read: \(error.localizedDescription)") }
        try Self.check(revision, of: path, options: options)
        return (path, revision)
    }

    /// The path of an item that is in the vault and on this Mac.
    func existingPath(of location: URL, access: VaultFileAccess) throws(CommandFailure) -> VaultPath {
        guard let path = path(of: location), path != .root else {
            throw CommandFailure("\(location.path(percentEncoded: false)) is not in the vault \(root.path(percentEncoded: false)).")
        }
        switch access.status(at: location) {
        case .failure(.failed(.ENOENT)): throw CommandFailure("There is no file \(location.path(percentEncoded: false)).")
        case .failure(let reason): throw CommandFailure("\(path.rawValue) cannot be read: \(DiagnosticPresenter.reason(for: reason)).")
        case .success(let status):
            guard !status.isInTheCloud else { throw CommandFailure("\(path.rawValue) is only in iCloud. Download it in Finder first; nothing was changed.") }
        }
        return path
    }

    static func check(_ revision: FileRevision, of path: VaultPath, options: WriteOptions) throws(CommandFailure) {
        guard let expectedHash = options.expectedHash, expectedHash != revision.digest else { return }
        throw CommandFailure("\(path.rawValue) changed since it was read: its hash is \(revision.digest). Nothing was changed.")
    }
}
