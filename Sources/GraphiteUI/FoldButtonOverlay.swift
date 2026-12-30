/**
 * File: FoldButtonOverlay.swift
 * -----------------------------
 * Layer: UI
 * Description: The chevrons beside what folds in the iPad's and iPhone's note editor, and the "…" after what is folded. The
 *              Mac's are in MacEditorFoldButtons.swift.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import UIKit

/// Lays a chevron over the text beside each heading and list item that folds. A chevron stays with its line while the line's
/// text is typed: a section's key has its header's text in it, so the buttons were made again for every letter.
@MainActor
final class FoldButtonOverlay {
    /// The buttons of one header on screen, and what they show now.
    private final class HeaderButtons {
        /// The section the buttons fold; another one when its header's text changes.
        var key: String
        let chevron: OutsetHitButton
        /// Made when a section is first shown folded: most never are.
        var ellipsis: UIButton?
        /// Where the header's line starts in the note.
        var lineStart = 0
        var shownState: ShownState?

        init(key: String, chevron: OutsetHitButton) {
            self.key = key
            self.chevron = chevron
        }

        func removeFromTextView() {
            chevron.removeFromSuperview()
            ellipsis?.removeFromSuperview()
        }
    }

    /// The fold and the header line a chevron was last set for. Reading `accessibilityLabel` back instead costs a lookup per
    /// button and frame while accessibility is on (VoiceOver, UI tests), a third of a scroll step's fold work when measured
    /// on 2026-12-04.
    private struct ShownState: Equatable {
        let isFolded: Bool
        let header: String
    }

    private static let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
    private static let foldedChevron = UIImage(systemName: "chevron.right", withConfiguration: symbolConfiguration)
    private static let unfoldedChevron = UIImage(systemName: "chevron.down", withConfiguration: symbolConfiguration)

    private var shownButtons: [String: HeaderButtons] = [:]
    /// Folds or unfolds the section with this key; set by the coordinator.
    var toggle: (String) -> Void = { _ in }
    /// Told of each new chevron, for the long press that lifts a block; set by the coordinator.
    var didMakeChevron: (UIView) -> Void = { _ in }

    /// The chevrons on screen by their section's key, for tests.
    var chevronsByKey: [String: UIButton] { shownButtons.mapValues(\.chevron) }

    /// Places the buttons of the lines TextKit has laid out on screen, and takes away the others.
    func place(regionsByStart: [Int: FoldableRegion], foldedKeys: Set<String>, source: NSString, in textView: UITextView) {
        guard !regionsByStart.isEmpty, let textLayoutManager = textView.textLayoutManager,
              let contentManager = textLayoutManager.textContentManager,
              let viewportRange = textLayoutManager.textViewportLayoutController.viewportRange else {
            removeAll()
            return
        }
        let documentStart = contentManager.documentRange.location
        var headers: [(region: FoldableRegion, fragment: NSTextLayoutFragment)] = []
        textLayoutManager.enumerateTextLayoutFragments(from: viewportRange.location, options: []) { fragment in
            let fragmentStart = contentManager.offset(from: documentStart, to: fragment.rangeInElement.location)
            if let region = regionsByStart[fragmentStart], NSMaxRange(region.headerRange) <= source.length, !fragment.textLineFragments.isEmpty {
                headers.append((region, fragment))
            }
            return fragment.rangeInElement.location.compare(viewportRange.endLocation) == .orderedAscending
        }
        var buttonsWithoutHeader = shownButtons
        for header in headers { buttonsWithoutHeader[header.region.key] = nil }
        for header in headers {
            let buttons = shownButtons[header.region.key] ?? buttonsForNewHeader(header.region, from: &buttonsWithoutHeader, in: textView)
            buttons.lineStart = header.region.headerRange.location
            show(header.region, isFolded: foldedKeys.contains(header.region.key), on: header.fragment, with: buttons, source: source, in: textView)
        }
        for (key, buttons) in buttonsWithoutHeader {
            buttons.removeFromTextView()
            shownButtons[key] = nil
        }
    }

    func removeAll() {
        for buttons in shownButtons.values { buttons.removeFromTextView() }
        shownButtons.removeAll()
    }

    /// The buttons for a header that had none: those of the header its line showed before, as when its text is typed, else
    /// new ones.
    private func buttonsForNewHeader(_ region: FoldableRegion, from unusedButtons: inout [String: HeaderButtons], in textView: UITextView) -> HeaderButtons {
        let buttons: HeaderButtons
        if let ofTheSameLine = unusedButtons.values.first(where: { buttons in buttons.lineStart == region.headerRange.location }) {
            unusedButtons[ofTheSameLine.key] = nil
            shownButtons[ofTheSameLine.key] = nil
            ofTheSameLine.key = region.key
            buttons = ofTheSameLine
        } else {
            buttons = makeButtons(for: region.key, in: textView)
        }
        shownButtons[region.key] = buttons
        return buttons
    }

    private func show(_ region: FoldableRegion, isFolded: Bool, on fragment: NSTextLayoutFragment, with buttons: HeaderButtons, source: NSString,
                      in textView: UITextView) {
        guard let firstLine = fragment.textLineFragments.first, let lastLine = fragment.textLineFragments.last else { return }
        let header = source.substring(with: region.headerRange)
        let indentLength = (header.prefix { character in character == " " || character == "\t" } as Substring).utf16.count
        let fragmentOrigin = CGPoint(x: textView.textContainerInset.left + fragment.layoutFragmentFrame.minX,
                                     y: textView.textContainerInset.top + fragment.layoutFragmentFrame.minY)
        let textStartX = firstLine.locationForCharacter(at: min(indentLength, max(0, firstLine.characterRange.length - 1))).x
        // The chevron is drawn at 11 points inside its button; with a finger's reach the area is 44 points
        // (`PhoneTapTargets.chevronAreaSize`).
        let size = PhoneTapTargets.chevronButtonSide
        let firstLineBounds = firstLine.typographicBounds
        buttons.chevron.frame = CGRect(x: max(2, fragmentOrigin.x + textStartX - size - 4),
                                       y: fragmentOrigin.y + firstLineBounds.minY + (firstLineBounds.height - size) / 2, width: size, height: size)
        // Set when the fold or the header changes, not on every frame of a scroll.
        let shownState = ShownState(isFolded: isFolded, header: header)
        if buttons.shownState != shownState {
            if buttons.shownState?.isFolded != isFolded {
                // The first showing is how the line is; a change of a shown line's fold turns the arrow.
                let turns = buttons.shownState != nil && !GraphiteMotion.isReduced
                showArrow(isFolded: isFolded, on: buttons.chevron, turning: turns)
            }
            buttons.shownState = shownState
            let headerText = header.trimmingCharacters(in: .whitespaces).drop { character in character == "#" }.trimmingCharacters(in: .whitespaces)
            buttons.chevron.accessibilityLabel = isFolded ? "Unfold \(headerText)" : "Fold \(headerText)"
            buttons.ellipsis?.isHidden = !isFolded
        }
        guard isFolded else { return }
        let ellipsis = buttons.ellipsis ?? makeEllipsis(of: buttons, in: textView)
        let lastLineBounds = lastLine.typographicBounds
        ellipsis.frame = CGRect(x: fragmentOrigin.x + lastLineBounds.maxX + 6,
                                y: fragmentOrigin.y + lastLineBounds.minY + (lastLineBounds.height - size) / 2, width: 34, height: size)
    }

    /// The arrow of an open or a folded section; turned from the one it had to the new one, as the reading view's is.
    private func showArrow(isFolded: Bool, on chevron: UIButton, turning: Bool) {
        let image = isFolded ? Self.foldedChevron : Self.unfoldedChevron
        guard turning else { return chevron.setImage(image, for: .normal) }
        UIView.performWithoutAnimation {
            chevron.setImage(image, for: .normal)
            chevron.layoutIfNeeded()
        }
        // The new arrow starts where the old one pointed, a quarter turn away. The button's own frame is set only
        // while it isn't turned, which the model value is at once.
        chevron.transform = CGAffineTransform(rotationAngle: isFolded ? .pi / 2 : -.pi / 2)
        GraphiteMotion.animate(GraphiteMotion.animation(for: .control)) { chevron.transform = .identity }
    }

    private func makeButtons(for key: String, in textView: UITextView) -> HeaderButtons {
        let chevron = OutsetHitButton(type: .system)
        // The secondary grey at full strength, open or folded (its direction tells which): at 40 % an open section's
        // chevron was 1.5:1 on white, under the 3:1 a control's symbol needs (measured 2026-12-04).
        chevron.tintColor = .secondaryLabel
        // The chevron takes a finger's tap a little outside its frame, mostly in the margin before it; on an iPad a Pencil or
        // pointer is held to the frame.
        chevron.hitOutset = UIEdgeInsets(top: PhoneTapTargets.chevronVerticalReach, left: PhoneTapTargets.chevronLeadingReach,
                                         bottom: PhoneTapTargets.chevronVerticalReach, right: PhoneTapTargets.chevronTrailingReach)
        chevron.keepsExactFrameForPrecisionInputs = UIDevice.current.userInterfaceIdiom != .phone
        let buttons = HeaderButtons(key: key, chevron: chevron)
        chevron.addAction(toggleAction(of: buttons), for: .primaryActionTriggered)
        textView.addSubview(chevron)
        // A heading's margin is mostly its chevron: a long press there lifts the heading.
        didMakeChevron(chevron)
        return buttons
    }

    private func makeEllipsis(of buttons: HeaderButtons, in textView: UITextView) -> UIButton {
        let ellipsis = UIButton(type: .system, primaryAction: toggleAction(of: buttons))
        ellipsis.setTitle("…", for: .normal)
        ellipsis.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        ellipsis.tintColor = .secondaryLabel
        ellipsis.backgroundColor = UIColor.tertiarySystemFill
        ellipsis.layer.cornerRadius = 6
        ellipsis.accessibilityLabel = "Unfold"
        textView.addSubview(ellipsis)
        buttons.ellipsis = ellipsis
        return ellipsis
    }

    /// Folds the section the buttons belong to when they are pressed, which can be another than the one they were made for.
    private func toggleAction(of buttons: HeaderButtons) -> UIAction {
        UIAction { [weak self, weak buttons] _ in
            guard let self, let buttons else { return }
            self.toggle(buttons.key)
        }
    }
}
#endif
