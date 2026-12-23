import Foundation

/// Why a connection or a copy failed, as values the settings page words.
public enum PostgreSQLMirrorError: Error, Equatable {
    /// The server (`host:port`) answered the connection with an error: its message, detail and hint.
    case connectionRefused(server: String, message: String)
    /// The settings ask for encryption and the server does not offer it.
    case encryptionUnavailable(server: String)
    /// Nothing answered at `server`; `reason` is the network's.
    case unreachable(server: String, reason: String)
    /// The server refused a statement of the copy: its message, detail and hint.
    case copyRefused(message: String)
    /// The copy stopped for another reason.
    case copyStopped(reason: String)

    static func connecting(_ error: any Error, to configuration: PostgreSQLMirrorConfiguration) -> PostgreSQLMirrorError {
        let server = "\(configuration.host):\(configuration.port)"
        if let serverError = error as? PostgreSQLServerError { return .connectionRefused(server: server, message: serverError.wholeMessage) }
        if error as? PostgreSQLConnectionError == .encryptionNotOffered { return .encryptionUnavailable(server: server) }
        return .unreachable(server: server, reason: description(of: error))
    }

    static func running(_ error: any Error) -> PostgreSQLMirrorError {
        if let serverError = error as? PostgreSQLServerError { return .copyRefused(message: serverError.wholeMessage) }
        if let mirrorError = error as? PostgreSQLMirrorError { return mirrorError }
        return .copyStopped(reason: description(of: error))
    }

    private static func description(of error: any Error) -> String {
        if let connectionError = error as? PostgreSQLConnectionError { return connectionError.reason }
        if let localizedError = error as? LocalizedError, let description = localizedError.errorDescription { return description }
        return String(describing: error)
    }
}
