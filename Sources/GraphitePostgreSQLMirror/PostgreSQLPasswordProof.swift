/**
 * File: PostgreSQLPasswordProof.swift
 * -----------------------------------
 * Layer: Index
 * Description: Shows a PostgreSQL server that Graphite knows the password without sending it (SCRAM-SHA-256), and the
 *              older MD5 way.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CryptoKit
import Foundation

/// The client's half of SCRAM-SHA-256 (RFC 5802 and 7677) as PostgreSQL uses it: the server knows the user from the start of
/// the connection, so no name is given, and the connection's certificate is not part of the proof.
struct PostgreSQLPasswordProof {
    static let mechanism = "SCRAM-SHA-256"
    private static let withoutChannelBinding = "n,,"

    let password: String
    /// Text no one can foresee, new for each connection.
    let nonce: String

    private var firstMessageCore: String { "n=,r=\(nonce)" }
    var firstMessage: String { Self.withoutChannelBinding + firstMessageCore }

    /// The answer to the server's challenge, and the signature the server must show in return.
    func answer(to challenge: String) throws -> (message: String, serverSignature: Data) {
        let attributes = Self.attributes(of: challenge)
        guard let wholeNonce = attributes["r"], wholeNonce.hasPrefix(nonce), wholeNonce.count > nonce.count,
              let salt = attributes["s"].flatMap({ text in Data(base64Encoded: text) }),
              let roundCount = attributes["i"].flatMap(UInt32.init), roundCount > 0 else {
            throw PostgreSQLConnectionError.unexpectedAnswer("a password challenge that makes no sense")
        }
        let saltedPassword = SymmetricKey(data: try Self.saltedPassword(Self.prepared(password), salt: salt, roundCount: roundCount))
        let clientKey = Data(HMAC<SHA256>.authenticationCode(for: Data("Client Key".utf8), using: saltedPassword))
        let serverKey = Data(HMAC<SHA256>.authenticationCode(for: Data("Server Key".utf8), using: saltedPassword))
        let answerWithoutProof = "c=\(Data(Self.withoutChannelBinding.utf8).base64EncodedString()),r=\(wholeNonce)"
        let signedText = Data([firstMessageCore, challenge, answerWithoutProof].joined(separator: ",").utf8)
        let clientSignature = HMAC<SHA256>.authenticationCode(for: signedText, using: SymmetricKey(data: Data(SHA256.hash(data: clientKey))))
        let proof = Data(zip(clientKey, clientSignature).map { keyByte, signatureByte in keyByte ^ signatureByte })
        return (answerWithoutProof + ",p=" + proof.base64EncodedString(),
                Data(HMAC<SHA256>.authenticationCode(for: signedText, using: SymmetricKey(data: serverKey))))
    }

    static func serverSignature(in message: String) -> Data? {
        attributes(of: message)["v"].flatMap { text in Data(base64Encoded: text) }
    }

    /// `a=1,b=2` by its letters. A value may hold `=` but no comma.
    private static func attributes(of message: String) -> [String: String] {
        let pairs = message.split(separator: ",").compactMap { attribute -> (String, String)? in
            let parts = attribute.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
        }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }

    /// One spelling for a password that can be typed in several, as PostgreSQL stores it (SASLprep).
    private static func prepared(_ password: String) -> String {
        guard !password.utf8.allSatisfy({ byte in byte < 0x80 }) else { return password }
        let mappedScalars = password.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            if scalar.properties.generalCategory == .spaceSeparator { return " " }
            return scalar.properties.isDefaultIgnorableCodePoint ? nil : scalar
        }
        return String(String.UnicodeScalarView(mappedScalars)).precomposedStringWithCompatibilityMapping
    }

    /// PBKDF2 with one block: each round signs the last, and all are joined.
    private static func saltedPassword(_ password: String, salt: Data, roundCount: UInt32) throws -> Data {
        let key = SymmetricKey(data: Data(password.utf8))
        var signature = Data(HMAC<SHA256>.authenticationCode(for: salt + [0, 0, 0, 1], using: key))
        var joined = Array(signature)
        for round in stride(from: 1, to: roundCount, by: 1) {
            // The server names the number of rounds, so a connection that is given up must not go on counting.
            if round.isMultiple(of: 1_024) { try Task.checkCancellation() }
            signature = Data(HMAC<SHA256>.authenticationCode(for: signature, using: key))
            for (position, byte) in signature.enumerated() { joined[position] ^= byte }
        }
        return Data(joined)
    }

    /// The password as servers before PostgreSQL 14 ask for it: hashed with the name, then with the server's salt.
    static func hashedPassword(_ password: String, userName: String, salt: [UInt8]) -> String {
        "md5" + hexadecimalMD5(Array(hexadecimalMD5(Array((password + userName).utf8)).utf8) + salt)
    }

    private static func hexadecimalMD5(_ bytes: [UInt8]) -> String {
        Insecure.MD5.hash(data: bytes).map { byte in String(format: "%02x", byte) }.joined()
    }
}
