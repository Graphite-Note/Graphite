/**
 * File: SpecialFileTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: A named pipe in a vault is passed over: nothing lists, reads, writes or copies it, and nothing waits for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import XCTest
@testable import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class SpecialFileTests: XCTestCase {
    /// A vault with a note, and a pipe that nobody writes to.
    private func makeVault() throws -> (vault: TemporaryVault, store: VaultStore, pipe: VaultPath) {
        let vault = try TemporaryVault.make(prefix: "SpecialFile", files: ["Lecture.md": "text", "Project/Notes.md": "notes"], for: self)
        for name in ["Pipe.md", "Project/Pipe"] { XCTAssertEqual(mkfifo(vault.location(of: name).path, 0o644), 0) }
        return (vault, VaultStore(root: vault.root), try VaultPath("Pipe.md"))
    }

    /// Each of these waited for ever, and with it every other read and save of the vault.
    func testNothingWaitsForANamedPipe() async throws {
        let (_, store, pipe) = try makeVault()
        func assertRefused(_ use: String, _ body: () async throws -> Void) async {
            do {
                try await body()
                XCTFail("\(use): there is nothing to read or write.")
            } catch {
                XCTAssertEqual(error as? GraphiteError,
                               .invalidFile("“Pipe.md” is not a file that can be opened: it is a named pipe, a socket or a device."), use)
            }
        }
        await assertRefused("read") { _ = try await store.read(pipe) }
        await assertRefused("revision") { _ = try await store.revision(of: pipe) }
        await assertRefused("stamp") { _ = try await store.fileStamp(of: pipe) }
        await assertRefused("append") { try await store.append(Data("more".utf8), at: pipe) }
        await assertRefused("save") { _ = try await store.save(Data("text".utf8), at: pipe, expecting: .absent) }
        await assertRefused("duplicate") { _ = try await store.duplicate(pipe) }
        await assertRefused("steady read") { _ = try SteadyFileBytes.read(pipe.url(in: store.root)) }

        let readings = await store.readTogether([pipe, try VaultPath("Lecture.md")])
        XCTAssertThrowsError(try readings[0].get())
        XCTAssertEqual(try readings[1].get().data, Data("text".utf8), "The files beside it are read all the same.")
    }

    func testANamedPipeIsNotListed() async throws {
        let (_, store, pipe) = try makeVault()
        let listed = try await store.children(of: .root).map(\.path.rawValue)
        XCTAssertEqual(listed, ["Project", "Lecture.md"])
        let entries = await store.entries(at: [pipe])
        XCTAssertEqual(entries, [pipe: nil])
        let isFile = try await store.regularFileExists(pipe)
        XCTAssertFalse(isFile)
    }

    /// The folder of a project whose `.git` holds a running program's socket could not be imported or copied at all.
    func testACopyOfAFolderLeavesNamedPipesOut() async throws {
        let (vault, store, _) = try makeVault()
        try FileManager.default.createSymbolicLink(atPath: vault.location(of: "Project/Link").path, withDestinationPath: "Pipe")
        let copy = try await store.duplicate(try VaultPath("Project"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.location(of: copy.rawValue).path).sorted(), ["Link", "Notes.md"])
    }

    func testAPluginsRequestsPassOverANamedPipe() async throws {
        let bridge = CommunityPluginVaultBridge(store: try makeVault().store) { .permanent }
        for operation in ["vault.list", "vault.listFolder"] {
            let answer = String(decoding: await bridge.respond(to: Data(#"{"operation":"\#(operation)","path":""}"#.utf8)), as: UTF8.self)
            XCTAssertTrue(answer.contains("Lecture.md") && !answer.contains("Pipe"), answer)
        }
        let write = #"{"operation":"vault.write","path":"Pipe.md","text":"more","expectation":{"kind":"replace"}}"#
        let answer = String(decoding: await bridge.respond(to: Data(write.utf8)), as: UTF8.self)
        XCTAssertTrue(answer.contains("named pipe"), answer)
    }
}
