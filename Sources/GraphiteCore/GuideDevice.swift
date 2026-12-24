/**
 * File: GuideDevice.swift
 * -----------------------
 * Layer: Core
 * Description: The devices that each have a Graphite Guide vault of their own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

/// A device with its own Graphite Guide vault (Docs/Guide-vault-todo.md, section 13): the iPhone's says nothing about
/// Apple Pencil, the Mac's says "click". The raw value names the device in a `graphite://guide?device=ipad` link.
public enum GuideDevice: String, CaseIterable, Sendable {
    case iPhone = "iphone"
    case iPad = "ipad"
    case mac
    /// A phone that opens into a small iPad with Apple Pencil: its guide has both.
    case iPhoneDuo = "duo"

    /// The device as Apple writes it, which is also the name of its folder in `Guide/Built`.
    public var name: String {
        switch self {
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .mac: "Mac"
        case .iPhoneDuo: "iPhone Duo"
        }
    }

    /// The device whose hardware calls itself `modelIdentifier` ("iPhone19,4"). `isPhone` decides for one not known here:
    /// a phone gets the iPhone's guide.
    public init(modelIdentifier: String, isPhone: Bool) {
        if Self.duoModelIdentifiers.contains(modelIdentifier) { self = .iPhoneDuo } else { self = isPhone ? .iPhone : .iPad }
    }

    private static let duoModelIdentifiers: Set<String> = ["iPhone19,4"]
}
