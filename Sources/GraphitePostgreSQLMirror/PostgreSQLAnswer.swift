/**
 * File: PostgreSQLAnswer.swift
 * ----------------------------
 * Layer: Index
 * Description: The messages a PostgreSQL server sends, read from the bytes as they arrive.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// What the server wants before it accepts the connection.
enum PostgreSQLSignInStep: Equatable, Sendable {
    case accepted
    case cleartextPassword
    case hashedPassword(salt: [UInt8])
    case passwordProof(mechanisms: [String])
    case passwordProofChallenge(String)
    case passwordProofEnd(String)
    case unsupported(code: Int32)
}

/// A message of the server, as far as Graphite acts on it.
enum PostgreSQLAnswer: Equatable, Sendable {
    case signIn(PostgreSQLSignInStep)
    case row(PostgreSQLRow)
    case failure(PostgreSQLServerError)
    case readyForStatement
    /// A notice, a setting, the count of rows and the like.
    case other(kind: UInt8)
}

/// Bytes received and not read yet, taken out one whole message at a time.
struct PostgreSQLAnswerBuffer {
    /// PostgreSQL's own limit for one message.
    private static let maximumMessageLength = 1_073_741_824
    private static let headerLength = 5

    private var bytes: [UInt8] = []
    private var position = 0

    mutating func append(_ data: Data) {
        // What was read leaves before more arrives, so the buffer never holds more than a message and one receipt.
        bytes.removeFirst(position)
        position = 0
        bytes.append(contentsOf: data)
    }

    /// The next message, or nil until the rest of it arrives.
    mutating func next() throws -> PostgreSQLAnswer? {
        guard bytes.count - position >= Self.headerLength else { return nil }
        let kind = bytes[position]
        let length = bytes[(position + 1)..<(position + Self.headerLength)].reduce(0) { length, byte in length << 8 | Int(byte) }
        guard length >= 4, length <= Self.maximumMessageLength else { throw PostgreSQLConnectionError.unexpectedAnswer("a message of \(length) bytes") }
        let end = position + 1 + length
        guard bytes.count >= end else { return nil }
        var fields = PostgreSQLFieldReader(bytes: bytes[(position + Self.headerLength)..<end])
        position = end
        return try Self.answer(kind: kind, fields: &fields)
    }

    private static func answer(kind: UInt8, fields: inout PostgreSQLFieldReader) throws -> PostgreSQLAnswer {
        switch kind {
        case UInt8(ascii: "R"): return .signIn(try signInStep(from: &fields))
        case UInt8(ascii: "D"): return .row(try row(from: &fields))
        case UInt8(ascii: "E"): return .failure(try serverError(from: &fields))
        case UInt8(ascii: "Z"): return .readyForStatement
        default: return .other(kind: kind)
        }
    }

    private static func signInStep(from fields: inout PostgreSQLFieldReader) throws -> PostgreSQLSignInStep {
        switch try fields.integer(Int32.self) {
        case 0: return .accepted
        case 3: return .cleartextPassword
        case 5: return .hashedPassword(salt: Array(try fields.bytes(count: 4)))
        case 10:
            var mechanisms: [String] = []
            while case let mechanism = try fields.terminatedText(), !mechanism.isEmpty { mechanisms.append(mechanism) }
            return .passwordProof(mechanisms: mechanisms)
        case 11: return .passwordProofChallenge(fields.remainingText())
        case 12: return .passwordProofEnd(fields.remainingText())
        case let code: return .unsupported(code: code)
        }
    }

    private static func row(from fields: inout PostgreSQLFieldReader) throws -> PostgreSQLRow {
        let columnCount = try fields.integer(Int16.self)
        guard columnCount >= 0 else { throw PostgreSQLConnectionError.unexpectedAnswer("a row of \(columnCount) columns") }
        return PostgreSQLRow(values: try (0..<columnCount).map { _ in
            let length = try fields.integer(Int32.self)
            return length < 0 ? nil : String(decoding: try fields.bytes(count: Int(length)), as: UTF8.self)
        })
    }

    private static func serverError(from fields: inout PostgreSQLFieldReader) throws -> PostgreSQLServerError {
        var texts: [UInt8: String] = [:]
        while case let field = try fields.integer(UInt8.self), field != 0 { texts[field] = try fields.terminatedText() }
        return PostgreSQLServerError(message: texts[UInt8(ascii: "M")] ?? "", detail: texts[UInt8(ascii: "D")], hint: texts[UInt8(ascii: "H")])
    }
}

/// Reads the fields of one message, never past its end.
private struct PostgreSQLFieldReader {
    var bytes: ArraySlice<UInt8>

    mutating func bytes(count: Int) throws -> ArraySlice<UInt8> {
        guard bytes.count >= count else { throw PostgreSQLConnectionError.unexpectedAnswer("a message that ends early") }
        defer { bytes = bytes.dropFirst(count) }
        return bytes.prefix(count)
    }

    mutating func integer<Integer: FixedWidthInteger>(_ type: Integer.Type) throws -> Integer {
        try bytes(count: Integer.bitWidth / 8).reduce(0) { integer, byte in integer << 8 | Integer(truncatingIfNeeded: byte) }
    }

    mutating func terminatedText() throws -> String {
        guard let end = bytes.firstIndex(of: 0) else { throw PostgreSQLConnectionError.unexpectedAnswer("a text without an end") }
        defer { bytes = bytes[(end + 1)...] }
        return String(decoding: bytes[..<end], as: UTF8.self)
    }

    mutating func remainingText() -> String {
        defer { bytes = bytes.suffix(0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
