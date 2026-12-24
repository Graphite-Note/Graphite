/**
 * File: AirtableImportRunTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: An import through Airtable's API into a vault, against a made-up base answered without a network: the token
 *              sent to Airtable's API alone and kept apart from Notion's, the tables written as bases with their records
 *              as notes, and a token Airtable refuses ending in a message.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
import NoteAppImport
@testable import GraphiteUI

/// A made-up base "Garden" with one table "Plants" of two records, one with a picture. Each answer is made from its
/// request alone, so the transport needs no state, and no request reaches a network.
private struct AirtableTestBase: AirtableTransport {
    /// The status every answer has when set, as Airtable answers a revoked token.
    var refusal: Int?

    func send(_ request: AirtableRequest) async throws -> AirtableResponse {
        func answer(_ status: Int, _ json: String) -> AirtableResponse { AirtableResponse(status: status, body: Array(json.utf8)) }
        if let refusal { return answer(refusal, #"{"error":{"type":"AUTHENTICATION_REQUIRED","message":"Authentication required"}}"#) }
        guard request.isAirtableAPI else { return AirtableResponse(status: 200, body: [1, 2, 3]) }
        switch String(request.url.dropFirst(AirtableAPIClient.baseAddress.count)).split(separator: "?").first.map(String.init) {
        case "meta/bases":
            return answer(200, #"{"bases":[{"id":"appGarden","name":"Garden","permissionLevel":"create"}]}"#)
        case "meta/bases/appGarden/tables":
            return answer(200, """
                {"tables":[{"id":"tblPlants","name":"Plants","primaryFieldId":"fldName","fields":[{"id":"fldName","name":"Name","type":"singleLineText"},\
                {"id":"fldCount","name":"Count","type":"number","options":{"precision":0}},{"id":"fldPicture","name":"Picture","type":"multipleAttachments"}],\
                "views":[{"id":"viwAll","name":"All plants","type":"grid"}]}]}
                """)
        case "appGarden/tblPlants":
            return answer(200, """
                {"records":[{"id":"recSage","createdTime":"2026-03-05T09:00:00.000Z","fields":{"fldName":"Sage","fldCount":4,\
                "fldPicture":[{"id":"attLeaf","url":"https://files.example.com/leaf.png","filename":"leaf.png"}]}},\
                {"id":"recMint","createdTime":"2026-03-06T09:00:00.000Z","fields":{"fldName":"Mint","fldCount":2}}]}
                """)
        default:
            return answer(404, #"{"error":"NOT_FOUND"}"#)
        }
    }
}

final class AirtableImportRunTests: XCTestCase {
    private func importing(from base: AirtableTestBase, into vault: TemporaryVault) async -> NoteAppImportSummary {
        let run = NoteAppImportRun(store: VaultStore(root: vault.root), pause: NoteAppImportPause(), filesDidChange: { _ in },
                                   importDate: Date(timeIntervalSince1970: 1_764_201_600), calendar: Calendar(identifier: .gregorian))
        let (_, continuation) = AsyncStream.makeStream(of: NoteAppImportProgress.self)
        let client = AirtableAPIClient(transport: base, clock: ImportContinuousClock(), policy: AirtableRequestPolicy(requestsPerSecond: 1_000))
        let summary = await run.runAirtable(client: client, into: .root, progress: continuation)
        continuation.finish()
        return summary
    }

    func testTheTokenGoesToAirtablesAPIAloneAndNeverToAFilesAddress() throws {
        let sender = AirtableURLSessionTransport(token: "pat_test").sender
        func authorization(of request: AirtableRequest) -> String? {
            sender.urlRequest(for: AirtableURLSessionTransport.readingRequest(request))?.value(forHTTPHeaderField: "Authorization")
        }
        XCTAssertEqual(authorization(of: AirtableRequest(url: "https://api.airtable.com/v0/meta/bases", isAirtableAPI: true)), "Bearer pat_test")
        XCTAssertNil(authorization(of: AirtableRequest(url: "https://files.example.com/leaf.png", isAirtableAPI: false)))
        XCTAssertNil(authorization(of: AirtableRequest(url: "https://api.airtable.com.example.com/v0/meta/bases", isAirtableAPI: true)))
        XCTAssertNil(authorization(of: AirtableRequest(url: "https://api.notion.com/v1/search", isAirtableAPI: true)))
        XCTAssertNil(sender.urlRequest(for: AirtableURLSessionTransport.readingRequest(AirtableRequest(url: "http://api.airtable.com/v0/meta/bases", isAirtableAPI: true))))
        var redirected = URLRequest(url: try XCTUnwrap(URL(string: "https://elsewhere.example.com/file")))
        redirected.setValue("Bearer pat_test", forHTTPHeaderField: "Authorization")
        XCTAssertNil(TokenRedirectGuard(apiHost: sender.apiHost).redirected(redirected).value(forHTTPHeaderField: "Authorization"))
    }

    func testAirtablesTokenIsKeptApartFromNotions() throws {
        let account = "test \(UUID().uuidString)"
        let airtable = NoteAppTokenStore.airtable(account: account), notion = NoteAppTokenStore.notion(account: account)
        defer { try? airtable.forgetToken() }
        try airtable.setToken(" pat_made_up\n")
        XCTAssertEqual(airtable.token(), "pat_made_up")
        XCTAssertNil(notion.token())
    }

    @MainActor func testATypedTokenIsKeptForTheNextImportAndForgottenOnRequest() throws {
        let store = NoteAppTokenStore.airtable(account: "test \(UUID().uuidString)")
        defer { try? store.forgetToken() }
        let entry = NoteAppTokenEntry(store: store)
        entry.readStore()
        XCTAssertFalse(entry.hasToken)
        XCTAssertNil(entry.tokenForImport())
        entry.typedToken = " pat_typed "
        XCTAssertEqual(entry.tokenForImport(), "pat_typed")
        let next = NoteAppTokenEntry(store: store)
        next.readStore()
        XCTAssertEqual(next.tokenForImport(), "pat_typed")
        next.forget()
        XCTAssertFalse(next.hasToken)
        XCTAssertNil(store.token())
    }

    func testATableBecomesABaseWithItsRecordsAsNotesAndTheirFiles() async throws {
        let vault = try TemporaryVault.make(prefix: "AirtableImport", files: ["Airtable/Kept.md": "already here"], for: self)
        let summary = await importing(from: AirtableTestBase(), into: vault)
        XCTAssertNil(summary.failureMessage)
        XCTAssertEqual(summary.folder?.rawValue, "Airtable 1")
        XCTAssertEqual([summary.noteCount, summary.baseCount, summary.attachmentCount], [2, 1, 1])
        XCTAssertTrue(vault.fileExists(at: "Airtable 1/Garden/Plants.base"))
        let sage = try vault.readText(at: "Airtable 1/Garden/Plants/Sage.md")
        XCTAssertTrue(sage.contains("Count: 4"), sage)
        XCTAssertEqual(try Data(contentsOf: vault.location(of: "Airtable 1/Garden/Plants/Attachments/leaf.png")), Data([1, 2, 3]))
        XCTAssertEqual(try vault.readText(at: "Airtable/Kept.md"), "already here")
    }

    func testATokenAirtableRefusesEndsInAMessageAndWritesNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "AirtableRefused", for: self)
        let summary = await importing(from: AirtableTestBase(refusal: 401), into: vault)
        XCTAssertEqual(summary.failureMessage?.hasPrefix("Airtable refused the token (Authentication required)."), true, summary.failureMessage ?? "")
        XCTAssertEqual(summary.noteCount, 0)
        XCTAssertFalse(vault.fileExists(at: "Airtable/Garden"))
    }
}
