/**
 * File: PostgreSQLRequest.swift
 * -----------------------------
 * Layer: Index
 * Description: The messages Graphite sends to a PostgreSQL server, as the bytes of its protocol.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// A value sent beside a statement, never written into it.
enum PostgreSQLParameter: Equatable, Sendable {
    case text(String)
    case texts([String])
    case integer(Int64)

    /// PostgreSQL's numbers for `text`, `text[]` and `bigint`.
    var typeIdentifier: Int32 {
        switch self {
        case .text: 25
        case .texts: 1009
        case .integer: 20
        }
    }

    var textForm: String {
        switch self {
        case .text(let text):
            return text
        case .texts(let texts):
            let elements = texts.map { text in "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\"" }
            return "{" + elements.joined(separator: ",") + "}"
        case .integer(let number):
            return String(number)
        }
    }
}

/// Messages of version 3 of PostgreSQL's protocol. Each but the first two starts with a letter for its kind; all have their
/// length, itself counted, before the rest.
enum PostgreSQLRequest {
    private static let protocolVersion: Int32 = 196_608
    private static let encryptionRequestCode: Int32 = 80_877_103

    static let encryption = message { body in body.append(encryptionRequestCode) }
    static let end = message("X") { _ in }

    static func startup(userName: String, databaseName: String) -> Data {
        message { body in
            body.append(protocolVersion)
            let settings = [("user", userName), ("database", databaseName), ("client_encoding", "UTF8"), ("application_name", "Graphite")]
            for (name, value) in settings {
                body.append(terminated: name)
                body.append(terminated: value)
            }
            body.append(UInt8(0))
        }
    }

    static func password(_ password: String) -> Data {
        message("p") { body in body.append(terminated: password) }
    }

    static func passwordProofStart(message text: String) -> Data {
        message("p") { body in
            body.append(terminated: PostgreSQLPasswordProof.mechanism)
            body.append(counted: text)
        }
    }

    static func passwordProofAnswer(_ text: String) -> Data {
        message("p") { body in body.append(contentsOf: text.utf8) }
    }

    /// One statement with its parameters, asking for every row, all in text form.
    static func statement(_ sql: String, parameters: [PostgreSQLParameter]) -> Data {
        let parameterCount = Int16(clamping: parameters.count)
        var messages = message("P") { body in
            body.append(terminated: "")
            body.append(terminated: sql)
            body.append(parameterCount)
            for parameter in parameters { body.append(parameter.typeIdentifier) }
        }
        messages += message("B") { body in
            body.append(terminated: "")
            body.append(terminated: "")
            body.append(Int16(0)) // Every parameter in text form.
            body.append(parameterCount)
            for parameter in parameters { body.append(counted: parameter.textForm) }
            body.append(Int16(0)) // Every column in text form.
        }
        messages += message("E") { body in
            body.append(terminated: "")
            body.append(Int32(0)) // All rows.
        }
        return messages + message("S") { _ in }
    }

    private static func message(_ kind: Character? = nil, _ write: (inout Data) -> Void) -> Data {
        var body = Data()
        write(&body)
        var message = Data()
        message.reserveCapacity(body.count + 5)
        if let kindByte = kind?.asciiValue { message.append(kindByte) }
        message.append(Int32(clamping: body.count + 4))
        message.append(body)
        return message
    }
}

private extension Data {
    mutating func append<Integer: FixedWidthInteger>(_ integer: Integer) {
        Swift.withUnsafeBytes(of: integer.bigEndian) { bytes in append(contentsOf: bytes) }
    }

    mutating func append(terminated text: String) {
        append(contentsOf: text.utf8)
        append(UInt8(0))
    }

    mutating func append(counted text: String) {
        append(Int32(clamping: text.utf8.count))
        append(contentsOf: text.utf8)
    }
}
