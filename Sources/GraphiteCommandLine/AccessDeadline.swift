/**
 * File: AccessDeadline.swift
 * --------------------------
 * Layer: Command Line
 * Description: Gives up on a file system call that never answers, as one does while macOS shows a privacy prompt nobody
 *              sees.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import Synchronization

/// The first access to a protected folder (Documents, Desktop, iCloud Drive) waits inside the system until its privacy prompt
/// is answered. Under an agent's hook nobody may see the prompt, so the call is made on a thread of its own and given up on.
enum AccessDeadline {
    static let standard: Duration = .seconds(20)

    /// The answer of `access`, or nil when `deadline` returns first. The thread of an access that never answers stays behind;
    /// the command ends right after.
    static func answer<Answer: Sendable>(of access: @escaping @Sendable () -> Answer,
                                         before deadline: @escaping @Sendable () async -> Void) async -> Answer? {
        await withCheckedContinuation { continuation in
            let gate = OnceGate(continuation)
            let thread = Thread { gate.resume(returning: access()) }
            thread.qualityOfService = .userInitiated
            thread.start()
            Task {
                await deadline()
                gate.resume(returning: nil)
            }
        }
    }

    private final class OnceGate<Answer: Sendable>: Sendable {
        private let continuation: Mutex<CheckedContinuation<Answer?, Never>?>

        init(_ continuation: CheckedContinuation<Answer?, Never>) { self.continuation = Mutex(continuation) }

        func resume(returning answer: Answer?) {
            continuation.withLock { waiting in
                waiting?.resume(returning: answer)
                waiting = nil
            }
        }
    }
}
