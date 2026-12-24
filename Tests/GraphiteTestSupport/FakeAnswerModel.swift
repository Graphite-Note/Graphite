/**
 * File: FakeAnswerModel.swift
 * ---------------------------
 * Layer: Tests
 * Description: A language model that answers what a test tells it to, so no test runs the device's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

/// Answers each request with the reply `respond` gives, one at a time.
public final class FakeAnswerModel: AnswerLanguageModel, @unchecked Sendable {
    /// What was asked of the model.
    public struct Request: Equatable, Sendable {
        public let prompt: String
        public let instructions: String
    }

    /// Thrown in place of a reply, as the model does when it declines.
    public struct Declined: Error {
        public init() {}
    }

    private let lock = NSLock()
    private var receivedRequests: [Request] = []
    private var currentUnavailability: AnswerModelUnavailability?
    private var respond: @Sendable (Request) throws -> String

    public let contextSize: Int

    public init(contextSize: Int = 8_192, unavailability: AnswerModelUnavailability? = nil,
                respond: @escaping @Sendable (Request) throws -> String = { _ in "[0]" }) {
        self.contextSize = contextSize
        currentUnavailability = unavailability
        self.respond = respond
    }

    /// The requests so far, in order.
    public var requests: [Request] { lock.withLock { receivedRequests } }

    public var unavailability: AnswerModelUnavailability? { lock.withLock { currentUnavailability } }

    public func setUnavailability(_ unavailability: AnswerModelUnavailability?) { lock.withLock { currentUnavailability = unavailability } }

    public func setReplies(_ respond: @escaping @Sendable (Request) throws -> String) { lock.withLock { self.respond = respond } }

    public func reply(to prompt: String, instructions: String, maximumReplyTokens: Int) async throws -> String {
        let request = Request(prompt: prompt, instructions: instructions)
        let respond = lock.withLock {
            receivedRequests.append(request)
            return self.respond
        }
        return try respond(request)
    }
}

extension FakeAnswerModel.Request {
    /// The three requests Ask Graphite makes, told apart by their instructions.
    public var isCheck: Bool { instructions.hasPrefix("You check answers") }
    public var isRewording: Bool { instructions.hasPrefix("You reword") }
    public var isAnswer: Bool { !isCheck && !isRewording }
}
