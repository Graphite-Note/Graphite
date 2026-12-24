/**
 * File: NoteAppAPITransport.swift
 * -------------------------------
 * Layer: UI
 * Description: How an import through Notion's or Airtable's API reaches it: its requests sent with URLSession, the token
 *              added to the requests to that API alone, and the clock the Importer keeps the API's rate by.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import NoteAppImport
import NotionImport

/// Sends requests with an ephemeral `URLSession`, which keeps no cookie or cache on disk. The token is added only to a
/// request the Importer marks for the API whose address is the API's, and taken off again when an answer sends the
/// request to another server, so a file's address never sees it.
struct TokenRequestSender: Sendable {
    /// The server of the API, the only one the token is sent to.
    let apiHost: String
    private let token: String
    private let session: URLSession

    init(apiHost: String, token: String) {
        self.apiHost = apiHost
        self.token = token
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        session = URLSession(configuration: configuration)
    }

    /// Sends `request`, which carries the token when it is marked for the API. The Importer has one kind of answer for every API.
    func send(_ request: NotionRequest) async throws -> NotionResponse {
        guard let urlRequest = urlRequest(for: request) else { throw URLError(.badURL) }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest, delegate: TokenRedirectGuard(apiHost: apiHost))
        } catch {
            throw Self.failure(of: error)
        }
        guard let answer = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let headers = answer.allHeaderFields.compactMap { name, value -> NotionHeader? in
            guard let name = name as? String else { return nil }
            return NotionHeader(name: name, value: "\(value)")
        }
        return NotionResponse(status: answer.statusCode, headers: headers, body: Array(data))
    }

    /// A lost connection as the summary and the report note say it. The system's error (a `URLError`, or a socket's POSIX
    /// error), described whole, would also name the address asked for, a file's with its signature. A request the import's
    /// end cancelled is no lost connection, and one the system ended by itself is not the person's Cancel.
    static func failure(of error: any Error) -> any Error {
        if Task.isCancelled { return CancellationError() }
        return ImportConnectionFailure(description: error.reasonInsideASentence)
    }

    /// The `URLRequest` of `request`: https only, the Importer's headers but any authorization of its own, and the
    /// token for the API. Nil for an address that is not https.
    func urlRequest(for request: NotionRequest) -> URLRequest? {
        guard let url = URL(string: request.url), url.scheme?.lowercased() == "https" else { return nil }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        for header in request.headers where header.name.lowercased() != "authorization" {
            urlRequest.setValue(header.value, forHTTPHeaderField: header.name)
        }
        if request.isNotionAPI, url.host?.lowercased() == apiHost {
            urlRequest.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = request.body.map { body in Data(body) }
        return urlRequest
    }
}

/// Why a request got no answer, in the system's words for a person.
struct ImportConnectionFailure: Error, Equatable, CustomStringConvertible {
    let description: String
}

/// Sends the requests of an import through Notion's API.
struct NotionURLSessionTransport: NotionTransport {
    let sender: TokenRequestSender

    init(token: String) {
        sender = TokenRequestSender(apiHost: "api.notion.com", token: token)
    }

    func send(_ request: NotionRequest) async throws -> NotionResponse { try await sender.send(request) }
}

/// Sends the requests of an import through Airtable's API, each of which only reads.
struct AirtableURLSessionTransport: AirtableTransport {
    let sender: TokenRequestSender

    init(token: String) {
        sender = TokenRequestSender(apiHost: "api.airtable.com", token: token)
    }

    func send(_ request: AirtableRequest) async throws -> AirtableResponse { try await sender.send(Self.readingRequest(request)) }

    /// `request` in the form the sender takes, marked for the API as the Importer marked it.
    static func readingRequest(_ request: AirtableRequest) -> NotionRequest {
        NotionRequest(method: "GET", url: request.url, headers: request.headers, isNotionAPI: request.isAirtableAPI)
    }
}

/// Takes the token off a request that an answer redirects to a server other than the API's.
final class TokenRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    private let apiHost: String

    init(apiHost: String) {
        self.apiHost = apiHost
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        redirected(request)
    }

    func redirected(_ request: URLRequest) -> URLRequest {
        guard request.url?.host?.lowercased() != apiHost else { return request }
        var stripped = request
        stripped.setValue(nil, forHTTPHeaderField: "Authorization")
        return stripped
    }
}

/// The Importer's clock: the monotonic `clock` it is given, counted from the moment the import starts, and waits that
/// end early when the import is cancelled.
struct ImportContinuousClock: NotionClock {
    private let clock: ContinuousClock
    private let start: ContinuousClock.Instant

    init(clock: ContinuousClock = ContinuousClock()) {
        self.clock = clock
        start = clock.now
    }

    func nowMilliseconds() -> Int64 {
        let elapsed = start.duration(to: clock.now)
        return elapsed.components.seconds * 1_000 + elapsed.components.attoseconds / 1_000_000_000_000_000
    }

    func sleep(milliseconds: Int64) async throws {
        try await clock.sleep(for: .milliseconds(milliseconds))
    }
}
