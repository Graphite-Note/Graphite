/**
 * File: DroppedTextItem.swift
 * ---------------------------
 * Layer: Tests
 * Description: An item as UIKit's text drop hands it to a text view's paste delegate, which remembers what the delegate
 *              answered.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import UIKit

/// An item of a drop as UIKit's text drop hands it to the paste delegate, which records what it was told to insert.
final class DroppedTextItem: NSObject, UITextPasteItem {
    enum Result: Equatable { case none, string, attributedString, attachment, noResult, defaultResult }

    let itemProvider: NSItemProvider
    private(set) var result = Result.none
    var localObject: Any? { nil }
    var defaultAttributes: [NSAttributedString.Key: Any] { [:] }

    init(_ provider: NSItemProvider) {
        itemProvider = provider
    }

    func setResult(string: String) { result = .string }
    func setResult(attributedString: NSAttributedString) { result = .attributedString }
    func setResult(attachment: NSTextAttachment) { result = .attachment }
    func setNoResult() { result = .noResult }
    func setDefaultResult() { result = .defaultResult }
}
#endif
