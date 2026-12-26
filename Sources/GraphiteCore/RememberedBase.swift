/**
 * File: RememberedBase.swift
 * --------------------------
 * Layer: Core
 * Description: The text of a `.base` file as it was last on this device, shown while the file is only in the cloud.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

/// What a `.base` file said when it was last on this device.
public struct RememberedBase: Equatable, Sendable {
    public let text: String
    /// Whether the file still has the size and the date it was read with: its text is then this one, wherever it is kept.
    public let isCurrent: Bool

    public init(text: String, isCurrent: Bool) {
        self.text = text
        self.isCurrent = isCurrent
    }
}
