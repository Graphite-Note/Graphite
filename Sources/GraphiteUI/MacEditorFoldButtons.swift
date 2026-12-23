/**
 * File: MacEditorFoldButtons.swift
 * --------------------------------
 * Layer: UI
 * Description: The chevrons beside what folds in the Mac's note editor, and the "…" after what is folded, as on the iPad. An
 *              open section's chevron shows while the pointer is over its header's line, as in Obsidian, a folded one always.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

@MainActor
final class MacEditorFoldButtons {
    private var chevrons: [String: NSButton] = [:]
    /// The "…" after each folded header, made when its section is first shown folded: most never are, and making one for
    /// every header that scrolled into view was half of what these buttons cost a scroll step.
    private var ellipses: [String: NSButton] = [:]
    /// What each chevron shows now, so a scroll step that changes neither leaves the button alone.
    private var shownStates: [String: ShownState] = [:]
    private static let foldedChevron = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
    private static let unfoldedChevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)

    /// The fold and the header line a chevron was last set for.
    private struct ShownState: Equatable {
        let isFolded: Bool
        let header: String
    }
    /// The height each header's first line takes in the text view, which shows its open chevron while the pointer is on it.
    private var headerLines: [String: ClosedRange<CGFloat>] = [:]
    /// The section whose header's line the pointer is over.
    private(set) var keyUnderPointer: String?
    /// Folds or unfolds the section with this key; set by the coordinator.
    var toggle: (String) -> Void = { _ in }
    private static let chevronSize: CGFloat = 18

    /// How many sections show a button now, for tests.
    var shownCount: Int { chevrons.count }

    /// Places the buttons of the lines TextKit has laid out on screen, and takes away the others.
    func place(regionsByStart: [Int: FoldableRegion], foldedKeys: Set<String>, source: NSString, in textView: NSTextView) {
        guard !regionsByStart.isEmpty, let textLayoutManager = textView.textLayoutManager, let contentManager = textLayoutManager.textContentManager,
              let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange else {
            removeAll()
            return
        }
        let origin = textView.textContainerOrigin
        let documentStart = contentManager.documentRange.location
        var keysInUse = Set<String>()
        textLayoutManager.enumerateTextLayoutFragments(from: viewportRange.location, options: []) { fragment in
            let fragmentStart = contentManager.offset(from: documentStart, to: fragment.rangeInElement.location)
            if let region = regionsByStart[fragmentStart], NSMaxRange(region.headerRange) <= source.length {
                keysInUse.insert(region.key)
                position(region, isFolded: foldedKeys.contains(region.key), on: fragment, origin: origin, source: source, in: textView)
            }
            return fragment.rangeInElement.location.compare(viewportRange.endLocation) == .orderedAscending
        }
        for key in Array(chevrons.keys) where !keysInUse.contains(key) {
            chevrons.removeValue(forKey: key)?.removeFromSuperview()
            ellipses.removeValue(forKey: key)?.removeFromSuperview()
            shownStates[key] = nil
            headerLines[key] = nil
        }
    }

    /// Shows the open chevron of the header line under the pointer, and hides the one it left.
    func pointerMoved(to windowPoint: CGPoint, in textView: NSTextView) {
        let y = textView.convert(windowPoint, from: nil).y
        showChevron(of: headerLines.first { _, line in line.contains(y) }?.key)
    }

    func pointerLeft() {
        showChevron(of: nil)
    }

    private func showChevron(of key: String?) {
        guard key != keyUnderPointer else { return }
        let previousKey = keyUnderPointer
        keyUnderPointer = key
        for changedKey in [previousKey, key].compactMap({ changedKey in changedKey }) {
            if let chevron = chevrons[changedKey], let state = shownStates[changedKey] {
                chevron.alphaValue = chevronAlpha(key: changedKey, isFolded: state.isFolded)
            }
        }
    }

    /// How strongly an open section's chevron shows under the pointer: 0.4 of the secondary grey was faint on the page
    /// and went unseen in a review of 2026-12-14.
    static let openChevronAlphaUnderPointer: CGFloat = 0.8

    /// A folded section's chevron at full strength, an open one's at `openChevronAlphaUnderPointer` under the pointer and
    /// hidden elsewhere.
    private func chevronAlpha(key: String, isFolded: Bool) -> CGFloat {
        isFolded ? 1 : key == keyUnderPointer ? Self.openChevronAlphaUnderPointer : 0
    }

    private func position(_ region: FoldableRegion, isFolded: Bool, on fragment: NSTextLayoutFragment, origin: CGPoint, source: NSString,
                          in textView: NSTextView) {
        let chevron = chevrons[region.key] ?? makeChevron(for: region.key, in: textView)
        guard let firstLine = fragment.textLineFragments.first, let lastLine = fragment.textLineFragments.last else { return }
        let fragmentOrigin = CGPoint(x: origin.x + fragment.layoutFragmentFrame.minX, y: origin.y + fragment.layoutFragmentFrame.minY)
        let header = source.substring(with: region.headerRange)
        let indentLength = (header.prefix { character in character == " " || character == "\t" } as Substring).utf16.count
        let textStartX = firstLine.locationForCharacter(at: min(indentLength, max(0, firstLine.characterRange.length - 1))).x
        let firstLineBounds = firstLine.typographicBounds
        chevron.frame = CGRect(x: max(2, fragmentOrigin.x + textStartX - Self.chevronSize - 4),
                               y: fragmentOrigin.y + firstLineBounds.minY + (firstLineBounds.height - Self.chevronSize) / 2,
                               width: Self.chevronSize, height: Self.chevronSize)
        let lineTop = fragmentOrigin.y + firstLineBounds.minY
        headerLines[region.key] = lineTop...(lineTop + max(firstLineBounds.height, Self.chevronSize))
        // Set when the fold or the header changes, not on every step of a scroll: a new image redraws the button.
        let shownState = ShownState(isFolded: isFolded, header: header)
        if shownStates[region.key] != shownState {
            shownStates[region.key] = shownState
            chevron.image = isFolded ? Self.foldedChevron : Self.unfoldedChevron
            chevron.alphaValue = chevronAlpha(key: region.key, isFolded: isFolded)
            let headerText = header.trimmingCharacters(in: .whitespaces).drop { character in character == "#" }.trimmingCharacters(in: .whitespaces)
            chevron.setAccessibilityLabel(isFolded ? "Unfold \(headerText)" : "Fold \(headerText)")
            ellipses[region.key]?.isHidden = !isFolded
        }
        guard isFolded else { return }
        let ellipsis = ellipses[region.key] ?? makeEllipsis(for: region.key, in: textView)
        let lastLineBounds = lastLine.typographicBounds
        ellipsis.frame = CGRect(x: fragmentOrigin.x + lastLineBounds.maxX + 6,
                                y: fragmentOrigin.y + lastLineBounds.minY + (lastLineBounds.height - Self.chevronSize) / 2,
                                width: 28, height: Self.chevronSize)
    }

    func removeAll() {
        for button in Array(chevrons.values) + Array(ellipses.values) { button.removeFromSuperview() }
        chevrons.removeAll()
        ellipses.removeAll()
        shownStates.removeAll()
        headerLines.removeAll()
    }

    private func makeChevron(for key: String, in textView: NSTextView) -> NSButton {
        let chevron = KeyedFoldButton(foldKey: key, owner: self)
        chevron.isBordered = false
        chevron.imagePosition = .imageOnly
        chevron.contentTintColor = .secondaryLabelColor
        textView.addSubview(chevron)
        chevrons[key] = chevron
        return chevron
    }

    private func makeEllipsis(for key: String, in textView: NSTextView) -> NSButton {
        let ellipsis = KeyedFoldButton(foldKey: key, owner: self)
        ellipsis.title = "…"
        ellipsis.isBordered = false
        ellipsis.setAccessibilityLabel("Unfold")
        textView.addSubview(ellipsis)
        ellipses[key] = ellipsis
        return ellipsis
    }

    fileprivate func buttonWasPressed(_ key: String) {
        toggle(key)
    }
}

/// A fold button that knows its section.
private final class KeyedFoldButton: NSButton {
    private let foldKey: String
    private weak var owner: MacEditorFoldButtons?

    init(foldKey: String, owner: MacEditorFoldButtons) {
        self.foldKey = foldKey
        self.owner = owner
        super.init(frame: .zero)
        target = self
        action = #selector(wasPressed)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func wasPressed() {
        owner?.buttonWasPressed(foldKey)
    }
}
#endif
