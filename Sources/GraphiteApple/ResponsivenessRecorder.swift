/**
 * File: ResponsivenessRecorder.swift
 * ----------------------------------
 * Layer: Apple
 * Description: Records each time Graphite stopped answering for a moment, with where the main thread
 *              was, on the devices where the developer turned it on.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 18/12/2026
 */

import Foundation
import os
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The clocks the recorder reads: for lengths, the uptime clock, which does not jump when the
/// time is set and stops while the device sleeps (`SuspendingClock`, `mach_absolute_time`), so a
/// pass across the Mac's sleep is not counted with the sleep; the wall clock for the dates written
/// (`WallClock`).
struct ResponsivenessClock: Sendable {
    let monotonicSeconds: @Sendable () -> Double
    let date: @Sendable () -> Date

    static let live: ResponsivenessClock = {
        let origin = SuspendingClock.now
        return ResponsivenessClock(monotonicSeconds: {
            let components = origin.duration(to: SuspendingClock.now).components
            return Double(components.seconds) + Double(components.attoseconds) / 1e18
        }, date: WallClock.currentDate)
    }()
}

/// What the app says of its state, for the recorder: off screen from here on, back on screen, and
/// possibly ended without another word.
struct ApplicationStateNotifications {
    /// The iPad and the iPhone; nil on the Mac, whose windows stay on screen.
    let wentToBackground: Notification.Name?
    let cameToForeground: Notification.Name?
    /// The app may not run again after this: the iPad and the iPhone end an app in the background
    /// without telling it, and the Mac's quits.
    let mayEnd: Notification.Name

    static var live: ApplicationStateNotifications {
        #if canImport(UIKit)
        ApplicationStateNotifications(wentToBackground: UIApplication.didEnterBackgroundNotification,
                                      cameToForeground: UIApplication.willEnterForegroundNotification,
                                      mayEnd: UIApplication.didEnterBackgroundNotification)
        #elseif canImport(AppKit)
        ApplicationStateNotifications(wentToBackground: nil, cameToForeground: nil, mayEnd: NSApplication.willTerminateNotification)
        #endif
    }
}

/// Records each time Graphite stopped answering for a moment, down to 50 ms, for the developer,
/// on the devices where it is turned on (`preferenceKey`); off, it creates and schedules nothing.
///
/// Two observers on the main run loop note when each pass begins (the loop wakes, or a nested
/// loop such as a menu's gives the thread back) and ends (the loop goes to sleep); nothing the
/// person does is answered in between. A pass of 50 ms or more is counted in its minute
/// (`ResponsivenessMinute`). From its own thread, every 20 ms, the recorder looks at a pass under
/// way: past 50 ms it samples where the main thread is and whether it runs or waits; past 250 ms,
/// while the main thread waits, it takes every thread's stack once, to see what it waits for.
/// A pass of 250 ms or more is written as a `hang` line with its stacks (`ResponsivenessLog`);
/// one still going after 3 seconds is written once while it goes on. `mark(note:)` writes the
/// passes of the last 30 seconds, for slowness the run loop does not show.
///
/// Time the process did not run is not a freeze. Lengths are on the uptime clock, which stops
/// while the device sleeps. The watch, or any work on its queue, starting a second or more after
/// the queue last ran means the process did not run in between (suspended in the background,
/// stopped, App Nap): that time is kept (`ProcessPauses`) and left out of the pass under way.
/// On the iPad and the iPhone, a pass that ends while the app is in the background is off screen
/// and not a freeze either (going to the background runs the app's observers and the app
/// switcher's snapshot, often for a second or more): it is not counted or sampled. The minute
/// under way is written as the app goes to the background or quits, as it may not run again.
public final class ResponsivenessRecorder: @unchecked Sendable {
    // Unchecked: `passState` is behind its lock; `runLoopObservers` and `applicationStateObservers` are used
    // on the main thread only; the main thread's port and stack are set on the main thread before the first timer
    // that reads them is scheduled, and never change; everything else is used on `watchQueue`.
    public static let shared = ResponsivenessRecorder()

    /// The preference that keeps recording on across launches; missing means off.
    public static let preferenceKey = "GraphiteRecordsResponsiveness"
    static let watchIntervalSeconds = 0.02
    static let hangSeconds = 0.25
    static let ongoingHangSeconds = 3.0
    static let lateWatchSeconds = 0.5
    static let processDidNotRunSeconds = 1.0
    static let maximumSamplesPerHang = 500
    static let keptStacksPerHang = 20
    static let maximumFramesPerSample = 96
    static let framesPerOtherThread = 32
    static let maximumOtherThreads = 64
    static let markLookBackSeconds = 30.0
    static let conditionsIntervalSeconds = 300.0

    private struct PassState {
        var busySinceUptime: Double?
        var serial: UInt64 = 0
        var isInBackground = false
    }

    private let passState = OSAllocatedUnfairLock(initialState: PassState())
    private let watchQueue = DispatchQueue(label: "com.graphite.study.responsiveness", qos: .userInitiated)
    private var runLoopObservers: [CFRunLoopObserver] = []
    /// The app's state (`ApplicationStateNotifications`). Main thread only.
    private var applicationStateObservers: [any NSObjectProtocol] = []
    #if canImport(Darwin)
    private var mainThreadPort: thread_act_t = 0
    #endif
    private var mainStack: ThreadStackBounds?
    private var timer: DispatchSourceTimer?
    private var log: ResponsivenessLog?
    /// When work on the watch queue last started, on the uptime clock.
    private var lastWatchUptime: Double = 0
    private var pauses = ProcessPauses()
    private var lastConditionsUptime: Double = 0
    private var samples: HangSamples?
    private var minute: ResponsivenessMinute?
    private var recentPasses: [RunLoopPass] = []
    private let mainStackReader = ThreadStackReader(capacity: ResponsivenessRecorder.maximumFramesPerSample)
    private let otherStackReader = ThreadStackReader(capacity: ResponsivenessRecorder.framesPerOtherThread)
    private let clock: ResponsivenessClock
    private let startsUnderDebugger: Bool
    private let notificationCenter: NotificationCenter
    private let applicationStateNotifications: ApplicationStateNotifications

    /// - Parameters:
    ///   - startsUnderDebugger: For tests, which hold the main thread on purpose.
    ///   - notificationCenter, applicationStateNotifications: Where and how the app says its state; for tests.
    init(clock: ResponsivenessClock = .live, startsUnderDebugger: Bool = false, notificationCenter: NotificationCenter = .default,
         applicationStateNotifications: ApplicationStateNotifications = .live) {
        self.clock = clock
        self.startsUnderDebugger = startsUnderDebugger
        self.notificationCenter = notificationCenter
        self.applicationStateNotifications = applicationStateNotifications
    }

    /// Whether the recorder runs. Main thread only.
    public var isRecording: Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        return !runLoopObservers.isEmpty
    }

    /// Starts when the preference is on. Main thread only.
    public func startIfTurnedOn(defaults: UserDefaults) {
        if defaults.bool(forKey: Self.preferenceKey) { start() }
    }

    /// Starts recording into `folder`. Not under a debugger, which stops the main thread at
    /// breakpoints on purpose. Main thread only.
    public func start(folder: URL? = ResponsivenessLog.defaultFolder) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard runLoopObservers.isEmpty, let folder, startsUnderDebugger || !MainThreadWatchdog.isDebuggerAttached else { return }
        #if canImport(Darwin)
        if mainThreadPort == 0 {
            mainThreadPort = mach_thread_self()
            mainStack = ThreadStackBounds(posixThread: pthread_self())
        }
        #endif
        let beginObserver = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity([.entry, .afterWaiting, .exit]).rawValue, true, Int.min
        ) { [weak self] _, _ in self?.passMayHaveBegun() }
        let endObserver = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, Int.max
        ) { [weak self] _, _ in self?.passEnded() }
        runLoopObservers = [beginObserver, endObserver].compactMap { observer in observer }
        for observer in runLoopObservers { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observeApplicationState()
        // Called during a pass: it is measured from here.
        passMayHaveBegun()
        let startUptime = clock.monotonicSeconds()
        watchQueue.async { [self] in
            let log = ResponsivenessLog(folder: folder)
            self.log = log
            lastWatchUptime = startUptime
            let date = clock.date()
            log.append(ResponsivenessStartLine(date: date, conditions: .current()), date: date)
            let timer = DispatchSource.makeTimerSource(queue: watchQueue)
            timer.schedule(deadline: .now() + Self.watchIntervalSeconds, repeating: Self.watchIntervalSeconds, leeway: .milliseconds(5))
            timer.setEventHandler { [weak self] in self?.watch() }
            self.timer = timer
            timer.resume()
        }
    }

    /// Stops recording and writes the minute under way. Main thread only.
    public func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !runLoopObservers.isEmpty else { return }
        for observer in runLoopObservers { CFRunLoopObserverInvalidate(observer) }
        runLoopObservers = []
        for observer in applicationStateObservers { notificationCenter.removeObserver(observer) }
        applicationStateObservers = []
        passState.withLock { state in
            state.busySinceUptime = nil
            state.isInBackground = false
        }
        watchQueue.async { [self] in
            timer?.cancel()
            timer = nil
            writeMinute(endingBefore: nil)
            let date = clock.date()
            log?.append(ResponsivenessStopLine(date: DiagnosticRecords.timestamp(date)), date: date)
            log = nil
            samples = nil
            recentPasses = []
            pauses = ProcessPauses()
        }
    }

    /// Writes a `mark` line with the passes of the last 30 seconds and what Graphite showed:
    /// the person saw something slow. Does nothing while the recorder is stopped.
    public func mark(note: String) {
        let date = clock.date()
        let uptime = clock.monotonicSeconds()
        let context = ResponsivenessContext.current()
        watchQueue.async { [self] in
            guard let log else { return }
            let passes = recentPasses.filter { pass in uptime - pass.endUptime <= Self.markLookBackSeconds }
            log.append(ResponsivenessLines.mark(note: note, date: date, uptime: uptime, recentPasses: passes,
                                                context: context, conditions: .current()), date: date)
        }
    }

    /// Notes when the app goes to the background and comes back, and writes the minute under way
    /// when the app may end. Main thread only.
    private func observeApplicationState() {
        let notifications = applicationStateNotifications
        if let wentToBackground = notifications.wentToBackground {
            applicationStateObservers.append(notificationCenter.addObserver(forName: wentToBackground, object: nil, queue: nil) { [weak self] _ in
                self?.passState.withLock { state in state.isInBackground = true }
            })
        }
        if let cameToForeground = notifications.cameToForeground {
            applicationStateObservers.append(notificationCenter.addObserver(forName: cameToForeground, object: nil, queue: nil) { [weak self] _ in
                self?.passState.withLock { state in state.isInBackground = false }
            })
        }
        applicationStateObservers.append(notificationCenter.addObserver(forName: notifications.mayEnd, object: nil, queue: nil) { [weak self] _ in
            self?.writeMinuteUnderWay()
        })
    }

    /// Writes the minute under way at once, and waits until it is written: the minute would
    /// otherwise be written only once it is over, and the app may not run again. A later pass of
    /// the same minute goes to a second line for that minute.
    private func writeMinuteUnderWay() {
        watchQueue.sync { writeMinute(endingBefore: nil) }
    }

    /// Waits until what was asked of the recorder so far is done and written; for tests.
    func waitForPendingWork() {
        watchQueue.sync {}
    }

    // MARK: The main thread's passes

    private func passMayHaveBegun() {
        let now = clock.monotonicSeconds()
        passState.withLock { state in
            guard state.busySinceUptime == nil else { return }
            state.busySinceUptime = now
            state.serial &+= 1
        }
    }

    private func passEnded() {
        let now = clock.monotonicSeconds()
        let began: (uptime: Double, serial: UInt64)? = passState.withLock { state in
            defer { state.busySinceUptime = nil }
            // Ended off screen: not a freeze.
            guard !state.isInBackground else { return nil }
            return state.busySinceUptime.map { uptime in (uptime, state.serial) }
        }
        guard let began, now - began.uptime >= RunLoopPassRange.shortestCountedSeconds else { return }
        let mode = CFRunLoopCopyCurrentMode(CFRunLoopGetMain()).map { mode in mode.rawValue as String } ?? "none"
        let pass = RunLoopPass(serial: began.serial, startUptime: began.uptime, endUptime: now, mode: mode, endDate: clock.date())
        watchQueue.async { [weak self] in self?.passFinished(pass) }
    }

    // MARK: On the watch queue

    private func passFinished(_ finishedPass: RunLoopPass) {
        let queueLateSeconds = noteWatchQueueRuns(now: clock.monotonicSeconds())
        var pass = finishedPass
        pass.notRunningSeconds = pauses.seconds(fromUptime: pass.startUptime, toUptime: pass.endUptime)
        pauses.forget(endingBefore: pass.endUptime)
        let passSamples = samples?.serial == pass.serial ? samples : nil
        if passSamples != nil { samples = nil }
        let watchDelay = max(passSamples?.latestWatchDelaySeconds ?? 0, queueLateSeconds, pass.notRunningSeconds)
        guard let log, pass.seconds >= RunLoopPassRange.shortestCountedSeconds else { return }
        writeMinute(endingBefore: pass.endDate)
        if minute == nil { minute = ResponsivenessMinute(minuteNumber: ResponsivenessMinute.minuteNumber(of: pass.endDate)) }
        minute?.add(pass, document: DiagnosticContext.value(for: DiagnosticContext.shownFileKey))
        recentPasses.removeAll { recentPass in pass.endUptime - recentPass.endUptime > Self.markLookBackSeconds }
        recentPasses.append(pass)
        guard pass.seconds >= Self.hangSeconds else { return }
        let line = ResponsivenessLines.hang(
            startDate: pass.startDate, milliseconds: pass.seconds * 1_000, mode: pass.mode, isOngoing: false,
            watchLateSeconds: watchDelay >= Self.lateWatchSeconds ? watchDelay : nil,
            samples: passSamples.map { passSamples in sampleFields(passSamples, includesStacks: !log.isDayFull(pass.endDate)) },
            conditions: .current())
        log.append(line, date: pass.endDate)
    }

    private func watch() {
        let now = clock.monotonicSeconds()
        let watchDelay = noteWatchQueueRuns(now: now)
        writeMinute(endingBefore: clock.date())
        writeConditionsIfDue(now: now)
        let busy = passState.withLock { state in
            state.isInBackground ? nil : state.busySinceUptime.map { uptime in (since: uptime, serial: state.serial) }
        }
        guard let busy else { return }
        let runningSeconds = now - busy.since - pauses.seconds(fromUptime: busy.since, toUptime: now)
        guard runningSeconds >= RunLoopPassRange.shortestCountedSeconds else { return }
        sampleMainThread(serial: busy.serial, busySinceUptime: busy.since, runningSeconds: runningSeconds, watchDelaySeconds: watchDelay)
    }

    /// How late work on the watch queue starts, against when the last work on it started and the
    /// watch's interval; a second or more late, the process did not run meanwhile, and that time is
    /// kept. Measured from starts, not ends: a suspension during the work itself is caught too.
    private func noteWatchQueueRuns(now: Double) -> Double {
        let lateSeconds = max(0, now - lastWatchUptime - Self.watchIntervalSeconds)
        lastWatchUptime = now
        if lateSeconds >= Self.processDidNotRunSeconds { pauses.add(fromUptime: now - lateSeconds, toUptime: now) }
        return lateSeconds
    }

    private func sampleMainThread(serial: UInt64, busySinceUptime: Double, runningSeconds: Double, watchDelaySeconds: Double) {
        #if canImport(Darwin)
        let activity = ThreadActivity(of: mainThreadPort)
        var current: HangSamples
        if let existing = samples, existing.serial == serial {
            current = existing
        } else {
            current = HangSamples(serial: serial, startUptime: busySinceUptime, startProcessorMicroseconds: activity?.processorMicroseconds)
        }
        current.latestWatchDelaySeconds = max(current.latestWatchDelaySeconds, watchDelaySeconds)
        if current.sampleCount < Self.maximumSamplesPerHang {
            let stack = mainStackReader.returnAddresses(of: mainThreadPort, stack: mainStack)
            current.add(stack: stack, runState: activity?.runState.rawValue ?? ThreadActivity.RunState.unknown.rawValue)
        }
        if runningSeconds >= Self.hangSeconds, current.otherThreads == nil, activity?.runState != .running {
            current.otherThreads = otherThreadStacks()
        }
        let writesOngoingLine = runningSeconds >= Self.ongoingHangSeconds && !current.hasWrittenOngoingLine
        if writesOngoingLine { current.hasWrittenOngoingLine = true }
        samples = current
        guard writesOngoingLine, let log else { return }
        let date = clock.date()
        let elapsedSeconds = clock.monotonicSeconds() - busySinceUptime
        let watchLateSeconds = current.latestWatchDelaySeconds
        log.append(ResponsivenessLines.hang(
            startDate: date.addingTimeInterval(-elapsedSeconds), milliseconds: runningSeconds * 1_000, mode: nil, isOngoing: true,
            watchLateSeconds: watchLateSeconds >= Self.lateWatchSeconds ? watchLateSeconds : nil,
            samples: sampleFields(current, includesStacks: !log.isDayFull(date)), conditions: .current()), date: date)
        #endif
    }

    private func sampleFields(_ samples: HangSamples, includesStacks: Bool) -> ResponsivenessLines.SampleFields {
        var processorMicroseconds: UInt64?
        #if canImport(Darwin)
        if let start = samples.startProcessorMicroseconds, let now = ThreadActivity(of: mainThreadPort)?.processorMicroseconds, now >= start {
            processorMicroseconds = now - start
        }
        #endif
        return ResponsivenessLines.sampleFields(samples, mainThreadProcessorMicroseconds: processorMicroseconds,
                                                keptStackCount: Self.keptStacksPerHang, includesStacks: includesStacks)
    }

    /// Every thread's state and stack but the watch's own, the main thread's included.
    private func otherThreadStacks() -> [ThreadSnapshot] {
        #if canImport(Darwin)
        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &threadList, &threadCount) == KERN_SUCCESS, let threadList else { return [] }
        defer {
            for index in 0..<Int(threadCount) { mach_port_deallocate(mach_task_self_, threadList[index]) }
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threadList)),
                          vm_size_t(Int(threadCount) * MemoryLayout<thread_act_t>.stride))
        }
        let watchThread = pthread_mach_thread_np(pthread_self())
        var snapshots: [ThreadSnapshot] = []
        for index in 0..<min(Int(threadCount), Self.maximumOtherThreads) where threadList[index] != watchThread {
            let thread = threadList[index]
            // The bounds take the threads' list lock, so they are read before anything is suspended.
            let bounds = ThreadStackBounds(of: thread)
            let activity = ThreadActivity(of: thread)
            let frames = otherStackReader.returnAddresses(of: thread, stack: bounds, maximumFrameCount: Self.framesPerOtherThread)
            snapshots.append(ThreadSnapshot(name: activity?.name ?? "", runState: activity?.runState.rawValue ?? "unknown",
                                            processorMilliseconds: activity.map { activity in activity.processorMicroseconds / 1_000 },
                                            isMainThread: thread == mainThreadPort, frames: frames))
        }
        return snapshots
        #else
        return []
        #endif
    }

    /// Writes the minute under way once `date` is in a later minute, or at once when nil.
    private func writeMinute(endingBefore date: Date?) {
        guard let current = minute else { return }
        if let date, ResponsivenessMinute.minuteNumber(of: date) == current.minuteNumber { return }
        minute = nil
        if !current.isEmpty { log?.append(current.line(), date: clock.date()) }
    }

    private func writeConditionsIfDue(now: Double) {
        guard now - lastConditionsUptime >= Self.conditionsIntervalSeconds, let log else { return }
        lastConditionsUptime = now
        let date = clock.date()
        log.append(ResponsivenessConditionsLine(date: DiagnosticRecords.timestamp(date), conditions: .current()), date: date)
    }
}
