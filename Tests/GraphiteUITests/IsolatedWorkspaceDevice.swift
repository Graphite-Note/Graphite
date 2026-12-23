/**
 * File: IsolatedWorkspaceDevice.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The device state of a workspace under test: a preferences suite of its own and temporary
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// The device state of a workspace under test: a preferences suite of its own and temporary
/// Caches and Application Support folders, so what the workspace remembers per vault, the
/// vault list, its indexes and its File recovery copies never reach the preferences or the
/// folders of the machine that runs the tests, and need no snapshot and restore.
///
/// Both are removed when the test ends. A second workspace made with `makeWorkspace()` is a
/// later launch of the app on the same device: it reads what the first one wrote.
@MainActor
struct IsolatedWorkspaceDevice {
    let deviceState: IsolatedDeviceState
    let temporaryFolders: TemporaryVault
    /// The device's Calendar and Reminders, which answer as a test sets them up: no workspace made here ever asks for
    /// the access of the machine running the tests, or reads its calendars or reminders.
    let calendarStore: FakeCalendarStore
    /// The calendar Calendar Copy writes, in memory: no workspace made here writes the calendars of the machine.
    let calendarCopyStore: FakeCalendarCopyStore
    /// The photo library, in memory: no workspace made here asks for access to the machine's photo library or adds to it.
    /// Nil on the Mac, as in the app, whose menus then have no save to Photos. A test that needs a library there, or
    /// another answer, sets its own before making a workspace.
    var photoLibrary: FakePhotoLibrary?

    /// The preferences the workspaces made here write to.
    var defaults: UserDefaults { deviceState.preferences }

    var applicationFolders: ApplicationFolders { .temporary(below: temporaryFolders.root) }

    /// A device that is removed after the test, whatever the test does.
    static func make(for testCase: XCTestCase) throws -> IsolatedWorkspaceDevice {
        let device = try IsolatedWorkspaceDevice()
        testCase.addTeardownBlock { device.remove() }
        return device
    }

    /// A device for a test bed that outlives one test: call `remove()` when it is done.
    init() throws {
        deviceState = try IsolatedDeviceState(prefix: "WorkspaceDevice")
        temporaryFolders = try TemporaryVault(prefix: "WorkspaceDeviceFolders")
        calendarStore = FakeCalendarStore()
        calendarCopyStore = FakeCalendarCopyStore(access: .notAsked)
        photoLibrary = ProcessServices.livePhotoLibrary() == nil ? nil : FakePhotoLibrary(access: .notAsked)
    }

    func remove() {
        deviceState.remove()
        temporaryFolders.remove()
    }

    /// Tests see a whole-vault change scanned at once; the spacing has tests of its own.
    var minimumSpacingOfSpacedScans = Duration.zero

    /// Services over this device, built anew: a vault list and preferences that read what
    /// is stored now. Read Aloud, when it is on, speaks through a silent fake that makes no
    /// sound (`PenTestSpeech`), keeps its preferences in this device's suite, and stays off
    /// the lock screen.
    func makeServices(makeReadAloudController: (@MainActor () -> ReadAloudController)? = nil) -> ProcessServices {
        let defaults = defaults
        return ProcessServices(defaults: defaults, applicationFolders: applicationFolders, minimumSpacingOfSpacedScans: minimumSpacingOfSpacedScans,
                               calendarStore: calendarStore, calendarCopyStore: calendarCopyStore, photoLibrary: photoLibrary) { startRefusal in
            // A controller a test gives keeps its own rules; the default one refuses as the app's does.
            makeReadAloudController?() ?? ReadAloudController(session: ReadAloudSession(speech: PenTestSpeech(), preferences: defaults),
                                                              preferences: defaults, startRefusal: startRefusal)
        }
    }

    /// A workspace on this device whose delays run on `clock`.
    func makeWorkspace(clock: any ApplicationClock = LiveApplicationClock(), vaultAtFirst: LastVaultReading.InWindow? = nil,
                       makeReadAloudController: (@MainActor () -> ReadAloudController)? = nil) -> WorkspaceModel {
        WorkspaceModel(processServices: makeServices(makeReadAloudController: makeReadAloudController), clock: clock, vaultAtFirst: vaultAtFirst)
    }
}
