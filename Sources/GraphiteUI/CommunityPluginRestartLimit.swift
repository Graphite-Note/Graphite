/**
 * File: CommunityPluginRestartLimit.swift
 * ---------------------------------------
 * Layer: UI
 * Description: How often the community plugins start again by themselves after their web content process ended, and
 *              which ends are the system's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// When Graphite was last in the background. WebKit does not say why the plugins' process ended, but on an iPad and an
/// iPhone the system stops a web page while another app is in front and ends its process when it needs the memory, which
/// Graphite hears of as it comes back. On the Mac plugins run on behind other apps, so nothing is excused there.
@MainActor
final class ApplicationAbsence: NSObject {
    /// What waited while Graphite was away reaches it at once.
    private static let timeToHearOfAnEnd = Duration.seconds(10)
    /// How often Graphite went to the background.
    private(set) var departureCount = 0
    private let clock: any ApplicationClock
    private var isAway = false
    private var returnTime: Duration?

    override convenience init() {
        #if canImport(UIKit)
        self.init(leaving: UIApplication.didEnterBackgroundNotification, returning: UIApplication.willEnterForegroundNotification)
        #else
        self.init(leaving: nil, returning: nil)
        #endif
    }

    init(leaving: Notification.Name?, returning: Notification.Name?, notificationCenter: NotificationCenter = .default,
         clock: any ApplicationClock = LiveApplicationClock()) {
        self.clock = clock
        super.init()
        guard let leaving, let returning else { return }
        notificationCenter.addObserver(self, selector: #selector(applicationDidLeave), name: leaving, object: nil)
        notificationCenter.addObserver(self, selector: #selector(applicationWillReturn), name: returning, object: nil)
    }

    @objc private func applicationDidLeave() {
        isAway = true
        departureCount += 1
    }

    @objc private func applicationWillReturn() {
        isAway = false
        returnTime = clock.now
    }

    /// Whether a page's process that ended just now was ended by the system while Graphite was away. Only a page started
    /// before Graphite left has that excuse: one started in the background or since the return has none, so plugins that
    /// end every page are still stopped, also while a sound keeps Graphite running in the background.
    /// - Parameter earlierDepartureCount: The `departureCount` as the page started.
    func explainsEnd(ofPageStartedAt earlierDepartureCount: Int) -> Bool {
        guard earlierDepartureCount < departureCount else { return false }
        if isAway { return true }
        guard let returnTime else { return false }
        return clock.now - returnTime < Self.timeToHearOfAnEnd
    }
}

/// The system ends the plugins' process now and then for its memory, and they start again. A plugin that crashes WebKit
/// ends it each time, and the plugins would start for ever: one that does as it loads with the processor busy all along,
/// one that does after a few minutes with everything it drew gone each time.
struct CommunityPluginRestartLimit {
    static let message = """
        Community plugins stopped several times within a short while, so Graphite does not start them again by itself. Turn off the plugin \
        you added or updated last in Settings › Community Plugins, then turn community plugins off and on.
        """
    /// An end after a longer run may be the system's, for its memory, and not the fault of a plugin that loads.
    private static let soonAfterStarting = Duration.seconds(120)
    private static let allowedRestarts = 2
    /// The system does not end the process this often within this time, however long each run was.
    private static let watchedTime = Duration.seconds(30 * 60)
    private static let allowedRestartsWithinWatchedTime = 5
    private var endsSoonAfterStarting = 0
    private var recentEnds: [ContinuousClock.Instant] = []
    /// Nil while the plugins start: an end meanwhile is always soon.
    private var startTime: ContinuousClock.Instant?

    mutating func didStart(at time: ContinuousClock.Instant) { startTime = time }

    /// Counts one end of the process, and tells whether the plugins may start again after it.
    mutating func mayStartAgain(afterEndingAt time: ContinuousClock.Instant) -> Bool {
        if let startTime, time - startTime > Self.soonAfterStarting { endsSoonAfterStarting = 0 }
        startTime = nil
        endsSoonAfterStarting += 1
        recentEnds.removeAll { end in time - end > Self.watchedTime }
        recentEnds.append(time)
        guard endsSoonAfterStarting > Self.allowedRestarts || recentEnds.count > Self.allowedRestartsWithinWatchedTime else { return true }
        // The person's own start begins the counts anew.
        endsSoonAfterStarting = 0
        recentEnds = []
        return false
    }
}
