/**
 * File: PostgreSQLTransport.swift
 * -------------------------------
 * Layer: Index
 * Description: The network connection under a PostgreSQL connection: opens it, encrypted or not, and sends and receives
 *              its bytes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import Network
import Security
import Synchronization

/// Bytes to and from a server, over Network.framework. Cancelling the task that waits for any step ends the connection.
final class PostgreSQLTransport: Sendable {
    private static let maximumBytesPerReceive = 262_144
    /// What TLS says of a certificate that is made out to another name, expired, or signed by nobody known.
    private static let refusedCertificateCodes: Set<OSStatus> = [
        errSSLBadCert, errSSLXCertChainInvalid, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired, errSSLCertNotYetValid, errSSLHostNameMismatch,
    ]

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "Graphite.PostgreSQLTransport", qos: .utility)
    private let waitingReason = Mutex<String?>(nil)

    /// Why the connection is still waiting, as the network says it: no route, no permission for the local network.
    var reasonForWaiting: String? { waitingReason.withLock { reason in reason } }

    /// - Returns: nil when `port` is no port.
    init?(host: String, port: Int, encryption: PostgreSQLMirrorConfiguration.TransportSecurity) {
        guard let portNumber = UInt16(exactly: port), let endpointPort = NWEndpoint.Port(rawValue: portNumber) else { return nil }
        connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: Self.parameters(for: encryption))
    }

    private static func parameters(for encryption: PostgreSQLMirrorConfiguration.TransportSecurity) -> NWParameters {
        let networkOptions = NWProtocolTCP.Options()
        networkOptions.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: networkOptions)
        let encryptionOptions = NWProtocolTLS.Options()
        switch encryption {
        case .off:
            return parameters
        case .verified:
            break
        case .preferred:
            // As `sslmode=prefer` does: encrypted against listening, whoever the certificate names.
            sec_protocol_options_set_verify_block(encryptionOptions.securityProtocolOptions,
                                                  { _, _, complete in complete(true) }, DispatchQueue.global(qos: .utility))
        }
        // The first is on top: PostgreSQL's request for encryption goes out below it, before the encryption starts.
        parameters.defaultProtocolStack.applicationProtocols = [encryptionOptions, NWProtocolFramer.Options(definition: PostgreSQLEncryptionRequest.definition)]
        return parameters
    }

    func open() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let waiting = Mutex<CheckedContinuation<Void, any Error>?>(continuation)
                connection.stateUpdateHandler = { [weak self] state in
                    guard let result = self?.outcome(of: state) else { return }
                    waiting.withLock { continuation in
                        defer { continuation = nil }
                        return continuation
                    }?.resume(with: result)
                }
                connection.start(queue: queue)
                // A cancellation from before the start did not reach the connection.
                if Task.isCancelled { connection.cancel() }
            }
        } onCancel: { connection.cancel() }
    }

    /// How opening ended, or nil while it goes on.
    private func outcome(of state: NWConnection.State) -> Result<Void, any Error>? {
        switch state {
        case .ready:
            return .success(())
        case .failed(let error):
            return .failure(Self.connectionError(for: error))
        case .waiting(let error):
            // The network would go on trying. A refusal is an answer; no route or no permission yet may still change.
            if Self.isAnswer(error) { return .failure(Self.connectionError(for: error)) }
            waitingReason.withLock { reason in reason = Self.description(of: error) }
            return nil
        case .cancelled:
            return .failure(CancellationError())
        case .setup, .preparing:
            return nil
        @unknown default:
            return nil
        }
    }

    private static func isAnswer(_ error: NWError) -> Bool {
        switch error {
        case .posix(let code): code == .ECONNREFUSED || code == PostgreSQLEncryptionRequest.notOfferedCode
        case .dns(let code): code == DNSServiceErrorType(kDNSServiceErr_NoSuchRecord) || code == DNSServiceErrorType(kDNSServiceErr_NoSuchName)
        case .tls: true
        case .wifiAware: false
        @unknown default: false
        }
    }

    private static func connectionError(for error: NWError) -> PostgreSQLConnectionError {
        if case .posix(PostgreSQLEncryptionRequest.notOfferedCode) = error { return .encryptionNotOffered }
        return .unreachable(reason: description(of: error))
    }

    private static func description(of error: NWError) -> String {
        switch error {
        case .posix(let code): String(cString: strerror(code.rawValue))
        case .tls(let status) where refusedCertificateCodes.contains(status): "its certificate is not one this device trusts for that address"
        case .tls(let status): "encryption failed (\(SecCopyErrorMessageString(status, nil).map { message in message as String } ?? String(status)))"
        case .dns: "its name was not found"
        case .wifiAware: error.debugDescription
        @unknown default: error.debugDescription
        }
    }

    func send(_ data: Data) async throws {
        try await endingWithTheTask {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    continuation.resume(with: error.map { error in .failure(Self.lossError(for: error)) } ?? .success(()))
                })
            }
        }
    }

    /// The next bytes from the server, at least one.
    func receive() async throws -> Data {
        try await endingWithTheTask {
            try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maximumBytesPerReceive) { data, _, _, error in
                    if let data, !data.isEmpty { return continuation.resume(returning: data) }
                    continuation.resume(throwing: error.map(Self.lossError) ?? .lost(reason: "the server closed the connection"))
                }
            }
        }
    }

    /// Ends the connection when the task is cancelled, which is then what the caller hears, however the network words it.
    private func endingWithTheTask<Answer: Sendable>(_ step: () async throws -> Answer) async throws -> Answer {
        do {
            return try await withTaskCancellationHandler(operation: step, onCancel: { connection.cancel() })
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }

    private static func lossError(for error: NWError) -> PostgreSQLConnectionError {
        .lost(reason: description(of: error))
    }

    func close() {
        connection.cancel()
    }
}
