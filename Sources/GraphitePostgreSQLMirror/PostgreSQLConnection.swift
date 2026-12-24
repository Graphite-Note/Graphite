/**
 * File: PostgreSQLConnection.swift
 * --------------------------------
 * Layer: Index
 * Description: One connection to a PostgreSQL server: signs in, runs one statement after another, and hands back the
 *              rows as text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CryptoKit
import Foundation
import GraphiteCore

/// One row of an answer, each value in PostgreSQL's text form; nil stands for NULL.
struct PostgreSQLRow: Equatable, Sendable {
    let values: [String?]

    func text(at column: Int) throws -> String {
        guard values.indices.contains(column), let value = values[column] else {
            throw PostgreSQLConnectionError.unexpectedAnswer("a value is missing")
        }
        return value
    }

    func integer(at column: Int) throws -> Int64 {
        guard let integer = Int64(try text(at: column)) else { throw PostgreSQLConnectionError.unexpectedAnswer("a value is not a number") }
        return integer
    }

    func flag(at column: Int) throws -> Bool {
        try text(at: column) == "t"
    }
}

/// A connection for one statement at a time: a second one may only start when the first has answered. It speaks version 3 of
/// PostgreSQL's protocol, which every server since 7.4 does, over the system's own networking and encryption.
actor PostgreSQLConnection {
    /// How long a server may take to answer and to accept the password.
    static let connectionTimeout: Duration = .seconds(10)

    private let transport: PostgreSQLTransport
    private var answers = PostgreSQLAnswerBuffer()

    init(transport: PostgreSQLTransport) {
        self.transport = transport
    }

    /// Connects and signs in. Throws `PostgreSQLServerError` when the server refuses, `PostgreSQLConnectionError` otherwise.
    static func connect(to configuration: PostgreSQLMirrorConfiguration, password: String, clock: any ApplicationClock) async throws -> PostgreSQLConnection {
        do {
            return try await connect(to: configuration, password: password, encryption: configuration.transportSecurity, clock: clock)
        } catch PostgreSQLConnectionError.encryptionNotOffered where configuration.transportSecurity == .preferred {
            return try await connect(to: configuration, password: password, encryption: .off, clock: clock)
        }
    }

    private static func connect(to configuration: PostgreSQLMirrorConfiguration, password: String,
                                encryption: PostgreSQLMirrorConfiguration.TransportSecurity, clock: any ApplicationClock) async throws -> PostgreSQLConnection {
        guard let transport = PostgreSQLTransport(host: configuration.host, port: configuration.port, encryption: encryption) else {
            throw PostgreSQLConnectionError.unreachable(reason: "\(configuration.port) is not a port")
        }
        let connection = PostgreSQLConnection(transport: transport)
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                defer { group.cancelAll() }
                group.addTask {
                    try await transport.open()
                    try await connection.signIn(userName: configuration.userName, databaseName: configuration.databaseName, password: password)
                }
                group.addTask {
                    try await clock.sleep(for: connectionTimeout)
                    throw PostgreSQLConnectionError.unreachable(reason: transport.reasonForWaiting ?? "it did not answer within 10 seconds")
                }
                try await group.next()
            }
            return connection
        } catch {
            transport.close()
            throw error
        }
    }

    // MARK: Signing in

    /// Signs in over the open connection. A server asks for it before it takes any statement.
    func signIn(userName: String, databaseName: String, password: String) async throws {
        try await transport.send(PostgreSQLRequest.startup(userName: userName, databaseName: databaseName))
        let nonce = SymmetricKey(size: .bits192).withUnsafeBytes { key in Data(key).base64EncodedString() }
        let passwordProof = PostgreSQLPasswordProof(password: password, nonce: nonce)
        var expectedServerSignature: Data?
        while true {
            switch try await nextAnswer() {
            case .signIn(.cleartextPassword):
                try await transport.send(PostgreSQLRequest.password(password))
            case .signIn(.hashedPassword(let salt)):
                try await transport.send(PostgreSQLRequest.password(PostgreSQLPasswordProof.hashedPassword(password, userName: userName, salt: salt)))
            case .signIn(.passwordProof(let mechanisms)):
                guard mechanisms.contains(PostgreSQLPasswordProof.mechanism) else {
                    throw PostgreSQLConnectionError.unsupportedSignIn(mechanisms.joined(separator: ", "))
                }
                try await transport.send(PostgreSQLRequest.passwordProofStart(message: passwordProof.firstMessage))
            case .signIn(.passwordProofChallenge(let challenge)):
                let answer = try passwordProof.answer(to: challenge)
                expectedServerSignature = answer.serverSignature
                try await transport.send(PostgreSQLRequest.passwordProofAnswer(answer.message))
            case .signIn(.passwordProofEnd(let message)):
                // The server shows that it knows the password too, so nothing is sent to one that only pretends to.
                guard let signature = expectedServerSignature, PostgreSQLPasswordProof.serverSignature(in: message) == signature else {
                    throw PostgreSQLConnectionError.serverNotProven
                }
                expectedServerSignature = nil
            case .signIn(.accepted):
                guard expectedServerSignature == nil else { throw PostgreSQLConnectionError.serverNotProven }
            case .signIn(.unsupported(let code)):
                throw PostgreSQLConnectionError.unsupportedSignIn("method \(code)")
            case .failure(let error):
                throw error
            case .readyForStatement:
                return
            case .row, .other:
                continue
            }
        }
    }

    // MARK: Statements

    /// Runs one statement, whose `$1`, `$2` and so on stand for `parameters`, and returns its rows.
    @discardableResult
    func run(_ sql: String, _ parameters: [PostgreSQLParameter] = []) async throws -> [PostgreSQLRow] {
        try await transport.send(PostgreSQLRequest.statement(sql, parameters: parameters))
        var rows: [PostgreSQLRow] = []
        var failure: PostgreSQLServerError?
        while true {
            switch try await nextAnswer() {
            case .row(let row): rows.append(row)
            case .failure(let error): failure = failure ?? error
            case .readyForStatement:
                // After an error too the server says when it takes the next statement.
                if let failure { throw failure }
                return rows
            case .signIn, .other: continue
            }
        }
    }

    private func nextAnswer() async throws -> PostgreSQLAnswer {
        while true {
            if let answer = try answers.next() { return answer }
            answers.append(try await transport.receive())
        }
    }

    /// Tells the server the connection ends, and ends it.
    func close() async {
        try? await transport.send(PostgreSQLRequest.end) // A server that is gone needs no goodbye.
        transport.close()
    }
}
