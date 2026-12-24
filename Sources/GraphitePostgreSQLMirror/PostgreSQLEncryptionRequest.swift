/**
 * File: PostgreSQLEncryptionRequest.swift
 * ---------------------------------------
 * Layer: Index
 * Description: Asks a PostgreSQL server for encryption in the plain bytes that come before it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import Network

/// PostgreSQL starts unencrypted: the client asks for encryption with a message of its own, the server answers with one byte,
/// and only then does TLS begin on the same connection. This sits below TLS, does that, and is then out of the way.
final class PostgreSQLEncryptionRequest: NWProtocolFramerImplementation {
    static let label = "PostgreSQLEncryptionRequest"
    static let definition = NWProtocolFramer.Definition(implementation: PostgreSQLEncryptionRequest.self)
    /// Marks a connection that ended because the server does not offer encryption.
    static let notOfferedCode = POSIXErrorCode.EPROTONOSUPPORT
    private static let accepted = UInt8(ascii: "S")

    init(framer: NWProtocolFramer.Instance) {}

    func start(framer: NWProtocolFramer.Instance) -> NWProtocolFramer.StartResult {
        framer.writeOutput(data: PostgreSQLRequest.encryption)
        return .willMarkReady
    }

    func handleInput(framer: NWProtocolFramer.Instance) -> Int {
        var answer: UInt8?
        _ = framer.parseInput(minimumIncompleteLength: 1, maximumLength: 1) { bytes, _ in
            answer = bytes?.first
            return answer == nil ? 0 : 1
        }
        guard let answer else { return 1 }
        guard answer == Self.accepted else {
            framer.markFailed(error: .posix(Self.notOfferedCode))
            return 0
        }
        framer.passThroughInput()
        framer.passThroughOutput()
        framer.markReady()
        return 0
    }

    /// Never asked: after the server's answer everything passes through.
    func handleOutput(framer: NWProtocolFramer.Instance, message: NWProtocolFramer.Message, messageLength: Int, isComplete: Bool) {}
    func wakeup(framer: NWProtocolFramer.Instance) {}
    func stop(framer: NWProtocolFramer.Instance) -> Bool { true }
    func cleanup(framer: NWProtocolFramer.Instance) {}
}
