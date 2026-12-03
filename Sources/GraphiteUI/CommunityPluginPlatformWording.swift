/**
 * File: CommunityPluginPlatformWording.swift
 * ------------------------------------------
 * Layer: UI
 * Description: What Settings › Community Plugins says about each installed plugin's fit for this device: whether it runs
 *              here, or is made for Obsidian's desktop app, and in the footer what of an editor-extending plugin does not run.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// The words of a plugin row's platform line and of the list's footer.
enum CommunityPluginPlatformWording {
    /// What a row says about the device. A plugin marked `isDesktopOnly` in its manifest is not loaded, as Obsidian's own
    /// mobile app does not load it.
    struct Line: Equatable {
        let text: String
        let systemImage: String
        let runsHere: Bool
    }

    /// - Parameters:
    ///   - deviceName: "iPhone", "iPad" or "Mac".
    static func line(for compatibility: CommunityPluginCompatibility, deviceName: String) -> Line {
        if compatibility.blockers.contains(.desktopOnly) {
            return Line(text: "Desktop only: made for Obsidian's desktop app, so it does not run on this \(deviceName).",
                        systemImage: "desktopcomputer", runsHere: false)
        }
        if !compatibility.canLoad {
            return Line(text: "Cannot run on this \(deviceName).", systemImage: "exclamationmark.triangle", runsHere: false)
        }
        return Line(text: "Runs on this \(deviceName).", systemImage: deviceName == "Mac" ? "laptopcomputer" : "iphone", runsHere: true)
    }

    /// The footer under the installed plugins.
    static func footer(deviceName: String) -> String {
        "A plugin marked desktop only needs Obsidian's desktop app and does not run on this \(deviceName). A plugin that adds to "
            + "Obsidian's editor (CodeMirror) loads, but the editor's own additions do not run, and its commands and views still do."
    }

    /// The device's name for these lines.
    static var currentDeviceName: String {
        #if canImport(UIKit)
        UIDevice.current.model
        #else
        "Mac"
        #endif
    }
}
