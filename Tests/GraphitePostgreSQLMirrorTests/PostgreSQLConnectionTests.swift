/**
 * File: PostgreSQLConnectionTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The PostgreSQL client against a server that answers from a script, over a real connection to this device.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Network
import Synchronization
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphitePostgreSQLMirror

/// `PostgreSQLConnection` against `ScriptedPostgreSQLServer`: signing in, statements, errors and a server that is not there.
final class PostgreSQLConnectionTests: XCTestCase {
    private static let accepted: [UInt8] = [0x52, 0, 0, 0, 8, 0, 0, 0, 0]
    private static let ready: [UInt8] = [0x5A, 0, 0, 0, 5, 0x49]

    private func configuration(port: UInt16, encryption: PostgreSQLMirrorConfiguration.TransportSecurity = .off) -> PostgreSQLMirrorConfiguration {
        PostgreSQLMirrorConfiguration(host: "127.0.0.1", port: Int(port), databaseName: "notes", userName: "user", transportSecurity: encryption)
    }

    private func connect(to server: ScriptedPostgreSQLServer, password: String = "pencil",
                         encryption: PostgreSQLMirrorConfiguration.TransportSecurity = .off) async throws -> PostgreSQLConnection {
        try await PostgreSQLConnection.connect(to: configuration(port: try await server.port(), encryption: encryption), password: password,
                                               clock: LiveApplicationClock())
    }

    // MARK: Signing in

    /// RFC 7677's own example, with the user's name left to the start of the connection as PostgreSQL does.
    func testThePasswordProofIsTheStandardsOwn() throws {
        let proof = PostgreSQLPasswordProof(password: "pencil", nonce: "rOprNGfwEbeRWgbNEkqO")
        let challenge = "r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096"
        let answer = try proof.answer(to: challenge)
        XCTAssertEqual(proof.firstMessage, "n,,n=,r=rOprNGfwEbeRWgbNEkqO")
        XCTAssertTrue(answer.message.hasPrefix("c=biws,r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,p="))
        XCTAssertEqual(String(answer.message.suffix(44)), Self.expectedProof)
        XCTAssertEqual(answer.serverSignature.base64EncodedString(), Self.expectedServerSignature)
        XCTAssertEqual(PostgreSQLPasswordProof.serverSignature(in: "v=" + Self.expectedServerSignature), answer.serverSignature)
    }

    /// Computed apart from Graphite with Python's `hashlib` and `hmac` for the example above with an empty name.
    private static let expectedProof = "qvT2SWdEH5Q06albL+hjSYuUhCG7VndFyzIb7CK4n9k="
    private static let expectedServerSignature = "3HO6Qt1M4MKJrmlKaoOqLAI0/0TV0HZe7J9H3MBtSOg="

    func testAChallengeThatDoesNotContinueTheNonceIsRefused() {
        let proof = PostgreSQLPasswordProof(password: "pencil", nonce: "abc")
        for challenge in ["r=abd1,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096", "r=abc,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096", "r=abc1,s=?,i=4096", "r=abc1,s=W22Z,i=0", ""] {
            XCTAssertThrowsError(try proof.answer(to: challenge), challenge)
        }
    }

    func testAnMD5ServerGetsTheHashedPasswordAndTheUserAndDatabaseAreNamedFirst() async throws {
        let server = try ScriptedPostgreSQLServer(for: self, answers: [
            [0x52, 0, 0, 0, 12, 0, 0, 0, 5, 1, 2, 3, 4],
            Self.accepted + Self.ready,
        ])
        try await connect(to: server).close()
        let messages = server.receivedText
        XCTAssertTrue(messages[0].contains("user\0user\0database\0notes\0"), messages[0])
        XCTAssertTrue(messages[1].hasSuffix("md54376eb6913b38f9aaff38dc7cf19ca76\0"), messages[1])
    }

    func testARefusedPasswordIsTheServersOwnError() async throws {
        let server = try ScriptedPostgreSQLServer(for: self, answers: [
            [0x52, 0, 0, 0, 8, 0, 0, 0, 3],
            ScriptedPostgreSQLServer.message("E", "SFATAL\0C28P01\0Mpassword authentication failed\0HAsk again.\0\0"),
        ])
        do {
            _ = try await connect(to: server)
            XCTFail("The server refused the password.")
        } catch {
            XCTAssertEqual(error as? PostgreSQLServerError, PostgreSQLServerError(message: "password authentication failed", detail: nil, hint: "Ask again."))
            XCTAssertEqual(PostgreSQLMirrorError.connecting(error, to: configuration(port: 5432)),
                           .connectionRefused(server: "127.0.0.1:5432", message: "password authentication failed Ask again."))
        }
    }

    func testAServerThatCannotShowItKnowsThePasswordIsNotUsed() async throws {
        for ending in [Self.accepted + Self.ready, ScriptedPostgreSQLServer.message("R", "\0\0\0\u{0C}v=AAAA") + Self.accepted + Self.ready] {
            let server = try ScriptedPostgreSQLServer(for: self, answering: { step, received in
                switch step {
                case 0: ScriptedPostgreSQLServer.message("R", "\0\0\0\u{0A}SCRAM-SHA-256-PLUS\0SCRAM-SHA-256\0\0")
                case 1: ScriptedPostgreSQLServer.message("R", "\0\0\0\u{0B}r=" + (received.split(separator: "r=").last ?? "") + "x,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096")
                default: ending
                }
            })
            do {
                _ = try await connect(to: server)
                XCTFail("The server's proof is missing or wrong.")
            } catch {
                XCTAssertEqual(error as? PostgreSQLConnectionError, .serverNotProven)
            }
        }
    }

    // MARK: Encryption

    func testAServerWithoutEncryptionIsUsedInPlainOnlyWhenThatIsAllowed() async throws {
        let refusal = [UInt8(ascii: "N")]
        let preferring = try ScriptedPostgreSQLServer(for: self, answering: { _, received in
            received.utf8.count == 8 ? refusal : Self.accepted + Self.ready
        })
        try await connect(to: preferring, encryption: .preferred).close()

        let verifying = try ScriptedPostgreSQLServer(for: self, answers: [refusal])
        do {
            _ = try await connect(to: verifying, encryption: .verified)
            XCTFail("The server offers no encryption.")
        } catch {
            XCTAssertEqual(error as? PostgreSQLConnectionError, .encryptionNotOffered)
        }
        XCTAssertEqual(verifying.receivedText, ["\0\0\0\u{08}\u{04}\u{D2}\u{16}/"], "Nothing but the request for encryption was sent.")
    }

    // MARK: Statements

    func testANumberIsSentAsText() {
        let statement = PostgreSQLRequest.statement("DELETE FROM a WHERE b = $1", parameters: [.integer(-7)])
        XCTAssertNotNil(statement.range(of: Data([0, 1, 0, 0, 0, 20])), "One parameter, a bigint.")
        XCTAssertNotNil(statement.range(of: Data([0, 0, 0, 2]) + Data("-7".utf8)))
    }

    func testRowsArriveInPiecesWithMissingValuesAndTheErrorOfAStatementLeavesTheConnectionUsable() async throws {
        let row = ScriptedPostgreSQLServer.message("D", "\0\u{03}\0\0\0\u{05}Été\0\0\0\u{02}42\u{FF}")
        let rowBytes = Array(row.dropLast(2)) + [0xFF, 0xFF, 0xFF, 0xFF]
        let wholeRow = [rowBytes[0], 0, 0, 0, UInt8(rowBytes.count - 1)] + rowBytes[5...]
        let server = try ScriptedPostgreSQLServer(for: self, answers: [
            Self.accepted + ScriptedPostgreSQLServer.message("S", "server_version\018.6\0") + Self.ready,
            ScriptedPostgreSQLServer.message("1", "") + ScriptedPostgreSQLServer.message("2", "") + wholeRow + wholeRow + ScriptedPostgreSQLServer.message("C", "SELECT 2\0") + Self.ready,
            ScriptedPostgreSQLServer.message("E", "Mrelation does not exist\0DNo such table.\0\0") + Self.ready,
            ScriptedPostgreSQLServer.message("C", "COMMIT\0") + Self.ready,
        ], bytesPerSend: 7)
        let connection = try await connect(to: server)
        let rows = try await connection.run("SELECT $1, $2", [.text("a"), .texts([#"b"c\d"#, "é"])])
        XCTAssertEqual(rows, Array(repeating: PostgreSQLRow(values: ["Été", "42", nil]), count: 2))
        XCTAssertEqual(try rows[0].integer(at: 1), 42)
        XCTAssertThrowsError(try rows[0].text(at: 2))
        XCTAssertThrowsError(try rows[0].integer(at: 0))
        XCTAssertTrue(server.receivedText[1].contains(#"{"b\"c\\d",""#), server.receivedText[1])

        do {
            try await connection.run("SELECT 1 FROM nothing")
            XCTFail("The server refused the statement.")
        } catch {
            XCTAssertEqual(PostgreSQLMirrorError.running(error), .copyRefused(message: "relation does not exist No such table."))
        }
        let rowsAfterwards = try await connection.run("COMMIT")
        XCTAssertEqual(rowsAfterwards, [])
        await connection.close()
    }

    func testBytesThatAreNoMessagesAreRefusedRatherThanWaitedFor() {
        for bytes: [UInt8] in [[0x44, 0, 0, 0, 3], [0x44, 0xFF, 0xFF, 0xFF, 0xFF], [0x44, 0, 0, 0, 6, 0, 1], [0x45, 0, 0, 0, 6, 0x4D, 0x61], [0x52, 0, 0, 0, 5, 0]] {
            var buffer = PostgreSQLAnswerBuffer()
            buffer.append(Data(bytes))
            XCTAssertThrowsError(try buffer.next(), "\(bytes)")
        }
    }

    // MARK: Failures

    func testAPortWithoutAServerIsReportedAtOnce() async throws {
        let server = try ScriptedPostgreSQLServer(for: self, answers: [])
        let port = try await server.port()
        await server.stop()
        do {
            _ = try await PostgreSQLConnection.connect(to: configuration(port: port), password: "", clock: NeverWakingClock())
            XCTFail("Nothing listens there.")
        } catch {
            XCTAssertEqual(error as? PostgreSQLConnectionError, .unreachable(reason: "Connection refused"))
        }
    }

    func testAServerThatNeverAnswersIsGivenUpAndOneThatHangsUpIsNoticed() async throws {
        let silent = try ScriptedPostgreSQLServer(for: self, answers: [])
        do {
            _ = try await PostgreSQLConnection.connect(to: configuration(port: try await silent.port()), password: "", clock: ImmediateClock())
            XCTFail("The server never answered.")
        } catch {
            XCTAssertEqual(error as? PostgreSQLConnectionError, .unreachable(reason: "it did not answer within 10 seconds"))
        }
        let leaving = try ScriptedPostgreSQLServer(for: self, answers: [Self.accepted + Self.ready, nil])
        let connection = try await connect(to: leaving)
        do {
            try await connection.run("SELECT 1")
            XCTFail("The server hung up.")
        } catch {
            guard case .lost = error as? PostgreSQLConnectionError else { return XCTFail("\(error)") }
        }
    }

    func testACancelledCopyDoesNotWaitForTheServer() async throws {
        let server = try ScriptedPostgreSQLServer(for: self, answers: [Self.accepted + Self.ready])
        let connection = try await connect(to: server)
        let work = Task { try await connection.run("SELECT pg_sleep(1000)") }
        await server.hasReceived(messages: 2)
        work.cancel()
        do {
            _ = try await work.value
            XCTFail("The statement never answered.")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}

private struct NeverWakingClock: ApplicationClock {
    var now: Duration { .zero }
    func sleep(for duration: Duration) async throws { try await LiveApplicationClock().sleep(for: .seconds(3_600)) }
}

private struct ImmediateClock: ApplicationClock {
    var now: Duration { .zero }
    func sleep(for duration: Duration) async throws { try await LiveApplicationClock().sleep(for: .milliseconds(100)) }
}
