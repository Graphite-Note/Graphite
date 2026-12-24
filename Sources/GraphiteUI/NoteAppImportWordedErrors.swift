/**
 * File: NoteAppImportWordedErrors.swift
 * -------------------------------------
 * Layer: UI
 * Description: The export and the vault as the Importer reads and writes them, with the errors of the system and of
 *              Graphite in words: the Importer's report note shows an error of a type it does not know as Swift describes
 *              it, "Error Domain=NSCocoaErrorDomain Code=513 …".
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import ImporterCore
import ImporterFileSystem

/// Turns errors into the Importer's `ReportedError`, whose message its report shows as it is.
enum NoteAppImportWordedErrors {
    /// The Importer's own errors describe themselves, and it tells some of them and a cancellation apart: they stay.
    static func worded(_ error: any Error) -> any Error {
        switch error {
        case is ReportedError, is ZipArchiveError, is InflaterError, is RandomAccessSourceError, is ImportDestinationError, is ImportUpdateError,
             is FileDescriptorIOError: error
        default: error.isCancellation ? error : ReportedError(error.reasonInsideASentence)
        }
    }

    /// The export's files, whose bytes are read later, page by page, with their errors in words.
    static func worded(_ files: [ExportFile]) -> [ExportFile] {
        files.map { file in
            ExportFile(pathComponents: file.pathComponents, size: file.size, origin: file.origin) {
                do { return WordedReader(reader: try await file.openReader()) } catch { throw worded(error) }
            }
        }
    }

    private struct WordedReader: ExportFileReading {
        var reader: any ExportFileReading

        mutating func read() async throws -> [UInt8]? {
            do { return try await reader.read() } catch { throw worded(error) }
        }
    }
}

/// The vault as `NoteAppImportDestination` writes it, with its errors in words.
struct NoteAppImportWordedDestination: UpdatingImportDestination {
    let destination: NoteAppImportDestination

    func createFolder(at path: ImporterCore.VaultPath) async throws {
        do { try await destination.createFolder(at: path) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func writeNewFile(_ contents: [UInt8], at path: ImporterCore.VaultPath) async throws {
        do { try await destination.writeNewFile(contents, at: path) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func createNewFile(at path: ImporterCore.VaultPath) async throws -> any ImportFileWriting {
        do { return WordedFile(file: try await destination.createNewFile(at: path)) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func names(inFolderAt path: ImporterCore.VaultPath) async throws -> [String] {
        do { return try await destination.names(inFolderAt: path) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func assignPropertyTypes(_ types: [String: ImporterCore.PropertyType]) async throws -> [String] {
        do { return try await destination.assignPropertyTypes(types) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func readFile(at path: ImporterCore.VaultPath) async throws -> [UInt8]? {
        do { return try await destination.readFile(at: path) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func replaceFile(at path: ImporterCore.VaultPath, expecting expected: [UInt8], with contents: [UInt8]) async throws {
        do { try await destination.replaceFile(at: path, expecting: expected, with: contents) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    func filePaths(inFolderAt path: ImporterCore.VaultPath) async throws -> [ImporterCore.VaultPath] {
        do { return try await destination.filePaths(inFolderAt: path) } catch { throw NoteAppImportWordedErrors.worded(error) }
    }

    /// An attachment being written piece by piece.
    private struct WordedFile: ImportFileWriting {
        let file: any ImportFileWriting

        func append(_ bytes: [UInt8]) async throws {
            do { try await file.append(bytes) } catch { throw NoteAppImportWordedErrors.worded(error) }
        }

        func close() async throws {
            do { try await file.close() } catch { throw NoteAppImportWordedErrors.worded(error) }
        }
    }
}
