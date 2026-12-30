import Foundation
import XCTest

/// A `UserDefaults` suite of its own, named with a fresh identifier, for a test whose
/// subject reads and writes its preferences through a `UserDefaults` it is given.
///
/// The suite is named by a path, so its file is in a temporary folder that goes with the test. A suite with a plain name
/// has its file in `~/Library/Preferences`, where emptying it leaves the file and removing the file does not last: the
/// system writes it again some seconds later. Full test runs had left 468,395 of them on one Mac (2026-12-29).
public struct IsolatedDeviceState: @unchecked Sendable {
    // `UserDefaults` is documented as thread-safe, and nothing here is mutable.
    public let suiteName: String
    public let preferences: UserDefaults
    private let folder: TemporaryVault

    /// Creates the suite. `prefix` says which test made one that a crashed run left behind.
    public init(prefix: String = "GraphiteTests") throws {
        folder = try TemporaryVault(prefix: prefix)
        let name = folder.location(of: "Preferences").path
        guard let suite = UserDefaults(suiteName: name) else {
            throw IsolatedDeviceStateError.suiteCannotBeCreated(name)
        }
        suiteName = name
        preferences = suite
    }

    /// A suite that is removed after the test, whatever the test does (before `tearDown()`
    /// runs, as XCTest runs registered teardown blocks first).
    @discardableResult
    public static func make(prefix: String = "GraphiteTests", for testCase: XCTestCase) throws -> IsolatedDeviceState {
        let state = try IsolatedDeviceState(prefix: prefix)
        testCase.addTeardownBlock { state.remove() }
        return state
    }

    public func remove() {
        // Emptied first, so the system has nothing left to write once the folder is gone.
        preferences.removePersistentDomain(forName: suiteName)
        folder.remove()
    }
}

public enum IsolatedDeviceStateError: Error, CustomStringConvertible {
    case suiteCannotBeCreated(String)

    public var description: String {
        switch self {
        case .suiteCannotBeCreated(let name): "UserDefaults could not create the suite \(name)."
        }
    }
}
