/**
 * File: ScriptedPostgreSQLServer.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A server on this device that speaks just enough of PostgreSQL's protocol to answer from a script.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import Network
import Synchronization
import XCTest

/// Answers each thing a client says that waits for an answer: the request for encryption, the start of a connection, a
/// password message, and a statement up to its `Sync`.
final class ScriptedPostgreSQLServer: Sendable {
    /// The bytes to answer with, nil to hang up; an empty answer says nothing.
    typealias Answering = @Sendable (_ step: Int, _ received: String) -> [UInt8]?

    private struct Session {
        var bytes: [UInt8] = []
        var requestStart = 0
        var isStarted = false
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "ScriptedPostgreSQLServer")
    private let answering: Answering
    private let bytesPerSend: Int
    private let received = Mutex<[String]>([])
    private let connections = Mutex<[NWConnection]>([])

    /// What the client said each time, one character for a byte.
    var receivedText: [String] { received.withLock { texts in texts } }

    convenience init(for test: XCTestCase, answers: [[UInt8]?], bytesPerSend: Int = .max) throws {
        try self.init(for: test, bytesPerSend: bytesPerSend) { step, _ in answers.indices.contains(step) ? answers[step] : [] }
    }

    init(for test: XCTestCase, bytesPerSend: Int = .max, answering: @escaping Answering) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.answering = answering
        self.bytesPerSend = bytesPerSend
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connections.withLock { connections in connections.append(connection) }
            connection.start(queue: queue)
            receive(from: connection, session: Session())
        }
        test.addTeardownBlock { [self] in await stop() }
    }

    func port() async throws -> UInt16 {
        if listener.state == .setup {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                listener.stateUpdateHandler = { [listener] state in
                    guard state != .setup else { return }
                    listener.stateUpdateHandler = nil
                    continuation.resume()
                }
                listener.start(queue: queue)
            }
        }
        return try XCTUnwrap(listener.port?.rawValue)
    }

    func stop() async {
        for connection in connections.withLock({ connections in connections }) { connection.cancel() }
        guard listener.state != .cancelled, listener.state != .setup else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { state in if state == .cancelled { continuation.resume() } }
            listener.cancel()
        }
    }

    /// Waits until the client has said `count` things.
    func hasReceived(messages count: Int) async {
        while receivedText.count < count, !Task.isCancelled { await Task.yield() }
    }

    private func receive(from connection: NWConnection, session: Session) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, error == nil else { return }
            var session = session
            session.bytes += data
            while let request = Self.nextRequest(in: &session) {
                let text = String(String.UnicodeScalarView(request.map { byte in Unicode.Scalar(byte) }))
                let step = received.withLock { texts in
                    texts.append(text)
                    return texts.count - 1
                }
                guard let answer = answering(step, text) else { return connection.cancel() }
                for start in stride(from: 0, to: answer.count, by: min(bytesPerSend, max(answer.count, 1))) {
                    connection.send(content: Data(answer[start..<min(start + min(bytesPerSend, answer.count), answer.count)]), completion: .idempotent)
                }
            }
            if !isComplete { receive(from: connection, session: session) }
        }
    }

    /// The bytes up to the end of the next message that waits for an answer.
    private static func nextRequest(in session: inout Session) -> [UInt8]? {
        while true {
            let headerLength = session.isStarted ? 1 : 0
            let rest = session.bytes[session.requestStart...]
            guard rest.count >= headerLength + 4 else { return nil }
            let length = rest.dropFirst(headerLength).prefix(4).reduce(0) { length, byte in length << 8 | Int(byte) }
            guard rest.count >= headerLength + length else { return nil }
            let kind = session.isStarted ? rest.first : nil
            session.requestStart += headerLength + length
            // The request for encryption is eight bytes; the start of the connection follows it.
            if !session.isStarted { session.isStarted = length > 8 }
            guard kind == nil || kind == UInt8(ascii: "p") || kind == UInt8(ascii: "S") else { continue }
            defer {
                session.bytes.removeFirst(session.requestStart)
                session.requestStart = 0
            }
            return Array(session.bytes[..<session.requestStart])
        }
    }

    /// A message of the server: its letter, its length and its content, which may hold any character as its UTF-8 bytes.
    static func message(_ kind: Unicode.Scalar, _ content: String) -> [UInt8] {
        let body = Array(content.utf8)
        return [UInt8(ascii: kind)] + withUnsafeBytes(of: Int32(body.count + 4).bigEndian, Array.init) + body
    }
}
