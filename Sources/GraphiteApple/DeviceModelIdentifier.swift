/**
 * File: DeviceModelIdentifier.swift
 * ---------------------------------
 * Layer: Apple
 * Description: What the hardware calls itself, such as iPad13,4.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

public enum DeviceModelIdentifier {
    /// `iPad13,4` on an iPad, `Mac14,2` on a Mac, and in a simulator the device it stands for; "?" when the system does not say.
    public static let current: String = {
        #if targetEnvironment(simulator)
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        #endif
        #if os(macOS)
        let name = "hw.model"
        #else
        let name = "hw.machine"
        #endif
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var characters = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &characters, &size, nil, 0) == 0 else { return "?" }
        return String(decoding: characters.prefix { character in character != 0 }.map { character in UInt8(bitPattern: character) }, as: UTF8.self)
    }()
}
