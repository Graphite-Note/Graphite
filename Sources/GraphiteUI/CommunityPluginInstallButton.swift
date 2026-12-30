/**
 * File: CommunityPluginInstallButton.swift
 * ----------------------------------------
 * Layer: UI
 * Description: The Install button of a plugin in the community browser, which turns into progress and then a tick.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI

/// What a plugin's Install button shows.
enum CommunityPluginInstallPhase: Equatable {
    case install
    case update
    case installing
    case installed

    init(isInstalled: Bool, isInstalling: Bool, wasJustInstalled: Bool) {
        self = isInstalling ? .installing : wasJustInstalled ? .installed : isInstalled ? .update : .install
    }

    var title: String {
        switch self {
        case .install: "Install"
        case .update: "Update"
        case .installing: "Installing"
        case .installed: "Installed"
        }
    }
}

/// One button through every phase, so it stretches into progress and ticks rather than being swapped for a spinner.
struct CommunityPluginInstallButton: View {
    let phase: CommunityPluginInstallPhase
    /// Whether another plugin is being installed, which holds this one back.
    let isOtherInstalling: Bool
    let install: () -> Void

    var body: some View {
        Button(action: install) {
            HStack(spacing: 5) {
                switch phase {
                case .installing:
                    ProgressView().controlSize(.small).transition(.opacity)
                case .installed:
                    Image(systemName: "checkmark").transition(GraphiteMotion.isReduced ? .opacity : .scale.combined(with: .opacity))
                    Text(phase.title).transition(.opacity)
                case .install, .update:
                    Text(phase.title).transition(.opacity)
                }
            }
        }
        .buttonStyle(.bordered)
        .disabled(phase == .installed || isOtherInstalling)
        .accessibilityLabel(phase.title)
        .animation(GraphiteMotion.animation(for: .control), value: phase)
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: phase) { _, newPhase in newPhase == .installed }
    }
}
