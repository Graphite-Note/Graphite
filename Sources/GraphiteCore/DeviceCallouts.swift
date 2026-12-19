/**
 * File: DeviceCallouts.swift
 * --------------------------
 * Layer: Core
 * Description: Callouts written for one kind of device (`> [!iphone]-`, `> [!ipad]-`, `> [!mac]-`), which start open on
 *              that device and folded on the others.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

/// The kind of device a note is shown on, as callouts written for one device name it.
public enum CalloutDevice: String, CaseIterable, Sendable {
    case iphone, ipad, mac

    /// The device a callout of `type` is written for, nil for any other callout.
    public init?(calloutType type: String) {
        self.init(rawValue: type.lowercased())
    }
}

extension CalloutFolding {
    /// How a callout starts when shown on `device`. Steps that differ by device are written as one callout per device,
    /// such as `> [!iphone]- iPhone`: the one for the device in hand starts open and the others start folded, so a
    /// reader sees their own device's steps and opens another's with a tap. Such a callout always folds, whatever its
    /// marker says. Any other callout starts as its `-` or `+` marker says (`written`).
    public static func starting(type: String, written: CalloutFolding, on device: CalloutDevice) -> CalloutFolding {
        guard let writtenFor = CalloutDevice(calloutType: type) else { return written }
        return writtenFor == device ? .expanded : .collapsed
    }
}
