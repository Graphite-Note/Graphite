/**
 * File: PostgreSQLConnectionError.swift
 * -------------------------------------
 * Layer: Index
 * Description: Why a PostgreSQL connection failed: what the server answered, or what went wrong before it could.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// An error the server answered with: its message, and the detail and hint it may add.
struct PostgreSQLServerError: Error, Equatable {
    let message: String
    let detail: String?
    let hint: String?

    /// All three, as `psql` prints them.
    var wholeMessage: String {
        [message, detail, hint].compactMap { part in part }.joined(separator: " ")
    }
}

/// What ended a connection when it was not the server's own refusal.
enum PostgreSQLConnectionError: Error, Equatable {
    /// Nothing answered; `reason` is the network's.
    case unreachable(reason: String)
    case encryptionNotOffered
    /// The connection ended in the middle of the work.
    case lost(reason: String)
    /// The server asks for a password in a way Graphite does not know.
    case unsupportedSignIn(String)
    /// The server could not show that it knows the password.
    case serverNotProven
    /// Something other than a PostgreSQL server, or a server that broke off within a message.
    case unexpectedAnswer(String)

    /// The reason in the middle of a sentence, without a full stop.
    var reason: String {
        switch self {
        case .unreachable(let reason), .lost(let reason): reason
        case .encryptionNotOffered: "it does not offer encryption"
        case .unsupportedSignIn(let method): "it asks for a password in a way Graphite does not know (\(method))"
        case .serverNotProven: "it could not show that it knows the password"
        case .unexpectedAnswer(let answer): "it did not answer as a PostgreSQL server does (\(answer))"
        }
    }
}
