/**
 * File: GettingStartedScreen.swift
 * --------------------------------
 * Layer: UI
 * Description: What the getting-started tour can point at on the screen as it is now: the device, whether the phone's
 *              Find Note and New Note are on it, and whether the bars stand on the side.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI

/// The screen the tour's steps are for. The device alone does not say which buttons are there: iPhone Duo has the phone's
/// bar closed and none open, where the tour waited for a Find Note that was not on the screen (2026-12-24).
struct GettingStartedScreen: Hashable, Sendable {
    let device: SettingsDevice
    /// Whether the phone's Links, Find Note and New Note are shown, at the bottom or in the side column.
    let hasPhoneBar: Bool
    /// Whether the system stands the bars on the side, with one button for the three views, which no popover can point
    /// at: the system draws what stands there.
    let barsStandOnSide: Bool

    init(device: SettingsDevice, isCompactWidth: Bool, barsStandOnSide: Bool = false) {
        self.device = device
        hasPhoneBar = device == .phone && isCompactWidth
        self.barsStandOnSide = barsStandOnSide
    }
}

extension EnvironmentValues {
    /// The screen the tour's steps are for, from the width and the side of the bars here.
    @MainActor var gettingStartedScreen: GettingStartedScreen {
        GettingStartedScreen(device: SettingsDevice.current, isCompactWidth: horizontalSizeClass == .compact, barsStandOnSide: sideBarsEdge != nil)
    }
}
