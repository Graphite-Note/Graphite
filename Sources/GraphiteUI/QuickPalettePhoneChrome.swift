/**
 * File: QuickPalettePhoneChrome.swift
 * -----------------------------------
 * Layer: UI
 * Description: What makes the iPhone's find panel easy to leave and to read: a Cancel button beside its field, a downward swipe
 *              that closes it (decided from where the finger was going), the room kept above the panel to tap, a soft top edge
 *              where rows are scrolled out of sight, the rows of the opening list dropped until its first heading fits, the panel
 *              kept where it is while a row's menu has the keyboard put away, and the Return key of its field.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 30/12/2026
 */

import SwiftUI

/// Whether a swipe down on the panel closes it: from where the finger would have taken the panel, not from where it stopped, so a
/// quick flick closes as surely as a long pull, and a slow pull that comes back keeps it.
enum PaletteSwipeToClose {
    /// The distance the swipe has to reach, projected.
    static let closingDistance: Double = 90
    /// Below this the finger has hardly moved, whatever its speed.
    static let minimumTranslation: Double = 16

    /// How far a closing panel travels: its own height and a little, which takes it behind the keyboard.
    static func exitDistance(panelHeight: Double) -> Double { max(panelHeight, closingDistance) + 40 }

    static func closes(translation: Double, velocity: Double) -> Bool {
        guard translation >= minimumTranslation else { return false }
        let projectedEnd = translation + GestureMotion.projectedDistance(velocity: velocity)
        return projectedEnd >= closingDistance
    }

    /// Where the panel follows the finger: down only, and less than the finger past the closing distance.
    static func followedOffset(translation: Double) -> Double {
        guard translation > 0 else { return 0 }
        return GestureMotion.rubberBanded(translation, lower: 0, upper: closingDistance, ceiling: closingDistance)
    }
}

/// How the find panel's results are sized on a phone.
enum PalettePhoneLayout {
    /// The room kept clear under the status bar, above the panel, which a tap there closes the panel from.
    static let tapOutsideStrip: CGFloat = 44

    /// How many of the farthest rows to drop from a list that is `contentHeight` tall in room for `maximumHeight`, from
    /// the rows' average height; at least one while it overflows, and never so many that fewer than one row stays.
    static func rowsToDrop(contentHeight: CGFloat, maximumHeight: CGFloat, rowCount: Int) -> Int {
        guard rowCount > 1, contentHeight > maximumHeight + 0.5 else { return 0 }
        let averageRowHeight = contentHeight / CGFloat(rowCount)
        let overflowingRows = Int(((contentHeight - maximumHeight) / averageRowHeight).rounded(.down))
        return min(max(overflowingRows, 1), rowCount - 1)
    }
}

/// A swipe down on the panel that follows the finger and closes it, as a sheet does.
struct PaletteSwipeHandle: ViewModifier {
    let isEnabled: Bool
    /// How far the panel has followed the finger, kept by the panel.
    @Binding var offset: CGFloat
    /// True from the moment a touch became a swipe until it is over: the row under the finger, which moves along with it,
    /// then does not open as the finger lifts.
    var isSwiping: Binding<Bool> = .constant(false)
    /// The panel's height, which says how far a closing panel has to go.
    var panelHeight: CGFloat = 0
    let close: () -> Void

    /// True while a finger swipes; goes back by itself, also when the system takes the touch away, as for a row's menu.
    @GestureState private var isFingerSwiping = false
    @State private var isClosing = false
    /// How fast the finger was going down as it let go, for the panel to start its way back with; nil when the system
    /// took the touch away.
    @State private var releaseVelocity: CGFloat?

    // In the screen's space: the panel moves with the finger, so its own space would cancel the movement out.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($isFingerSwiping) { _, isFingerSwiping, _ in isFingerSwiping = true }
            .onChanged { value in
                isSwiping.wrappedValue = true
                offset = PaletteSwipeToClose.followedOffset(translation: value.translation.height)
            }
            .onEnded { value in
                releaseVelocity = value.velocity.height
                guard PaletteSwipeToClose.closes(translation: value.translation.height, velocity: value.velocity.height) else { return }
                isClosing = true
                // On downward at the finger's speed, and closed once it is out of the way.
                let end = PaletteSwipeToClose.exitDistance(panelHeight: panelHeight)
                withAnimation(thrown(velocity: value.velocity.height, from: offset, to: end), completionCriteria: .logicallyComplete) {
                    offset = end
                } completion: { close() }
            }
    }

    private func thrown(velocity: CGFloat, from start: CGFloat, to end: CGFloat) -> Animation? {
        GraphiteMotion.thrown(relativeVelocity: GestureMotion.relativeVelocity(velocity: CGVector(dx: 0, dy: velocity),
                                                                              from: CGPoint(x: 0, y: start), to: CGPoint(x: 0, y: end)))
    }

    // One view tree whatever the state: switching between `if` branches gave the scrolling list a new identity each time
    // it reached its top, which sent it back to its bottom. The mask turns the gesture on or off instead.
    // Beside the rows' own touches, not before them: with a higher priority the swipe kept a row from looking pressed until
    // the finger had lifted (HUNT-1232).
    func body(content: Content) -> some View {
        content
            .simultaneousGesture(swipe, including: isEnabled ? .all : .subviews)
            .onChange(of: isFingerSwiping) {
                guard !isFingerSwiping else { return }
                // A turn later: the row's button hears of the lifted finger in this one.
                Task {
                    isSwiping.wrappedValue = false
                    if !isClosing {
                        let animation = releaseVelocity.map { velocity in thrown(velocity: velocity, from: offset, to: 0) }
                        withAnimation(animation ?? GraphiteMotion.animation(for: .control)) { offset = 0 }
                    }
                    releaseVelocity = nil
                }
            }
    }
}

/// Whether a palette's field has the keyboard, which the palette tells its overlay.
struct PaletteFieldFocusedPreferenceKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Whether a palette closes because of a choice in a row's menu, told by the palette in the moment of the choice: a view that
/// is closing hears of no more changes of its state.
@MainActor
final class PaletteClosingFromMenu {
    var isClosing = false
}

extension EnvironmentValues {
    /// Set by the palette's overlay, nil outside one.
    @Entry var paletteClosingFromMenu: PaletteClosingFromMenu? = nil
}

/// Keeps a phone's panel where it is while the menu of a row is open. The system puts the keyboard away for the menu and
/// brings it back afterwards; the panel sank with it and its list grew, so the row lifted for the menu lay over another one
/// (HUNT-1232). The field keeps the keyboard's focus meanwhile, which tells this from a panel that closes.
struct PaletteKeptWithoutKeyboard: ViewModifier {
    let isCompactWidth: Bool
    /// Once a choice in the menu closes the panel, it fades where it is: the system still brings the keyboard back for a moment.
    let closingFromMenu: PaletteClosingFromMenu
    /// The size the panel has above the keyboard.
    @Binding var availableSize: CGSize?
    /// The height the keyboard had, kept free under the panel; nil while the panel follows the keyboard.
    @State private var keptKeyboardHeight: CGFloat?
    @State private var isFieldFocused = false

    /// The least a keyboard leaves: less is its row of suggestions or another keyboard, which the panel follows.
    private static let minimumKeyboardHeight: CGFloat = 120

    /// The height to keep free as the panel's room changes, nil to follow the change. A window that turned or was resized has
    /// another width.
    static func keyboardHeightToKeep(from previousSize: CGSize?, to size: CGSize, isFieldFocused: Bool) -> CGFloat? {
        guard isFieldFocused, let previousSize, abs(previousSize.width - size.width) < 1 else { return nil }
        let keyboardHeight = size.height - previousSize.height
        return keyboardHeight >= minimumKeyboardHeight ? keyboardHeight : nil
    }

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onGeometryChange(for: CGSize.self) { geometry in geometry.size } action: { size in roomChanged(to: size) }
            .padding(.bottom, keptKeyboardHeight ?? 0)
            .ignoresSafeArea(keptKeyboardHeight == nil ? [] : .keyboard, edges: .bottom)
            .onPreferenceChange(PaletteFieldFocusedPreferenceKey.self) { isFocused in isFieldFocused = isFocused }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                if !closingFromMenu.isClosing { keptKeyboardHeight = nil }
            }
        #else
        content.onGeometryChange(for: CGSize.self) { geometry in geometry.size } action: { size in availableSize = size }
        #endif
    }

    #if os(iOS)
    private func roomChanged(to size: CGSize) {
        guard isCompactWidth, keptKeyboardHeight == nil,
              let keyboardHeight = Self.keyboardHeightToKeep(from: availableSize, to: size, isFieldFocused: isFieldFocused || closingFromMenu.isClosing) else {
            availableSize = size
            return
        }
        // At once, in the update in which the room grew: the panel has not moved yet, and stays.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { keptKeyboardHeight = keyboardHeight }
    }
    #endif
}

/// The palette's field. On an iPhone it reads Return as a line break and asks for the selected row: a one-line field gives the
/// keyboard away before it reports Return, so the keyboard sank and came back when the choice opened another list or went back
/// to the note, with the closing panel drawn a second time (HUNT-1237).
struct PaletteQueryField: View {
    let prompt: String
    @Binding var query: String
    let promptColor: Color
    let submit: () -> Void

    var body: some View {
        let promptText = Text(prompt).foregroundStyle(promptColor)
        if SettingsDevice.current == .phone {
            TextField(prompt, text: Binding { query } set: { text in takeTyped(text) }, prompt: promptText, axis: .vertical).lineLimit(1)
        } else {
            TextField(prompt, text: $query, prompt: promptText)
        }
    }

    private func takeTyped(_ text: String) {
        if PaletteReturnKey.isPressed(turning: query, into: text) { submit() } else { query = PaletteReturnKey.onOneLine(text) }
    }
}

/// Return in a phone's find field, which arrives as a line break in its text. Pure values.
enum PaletteReturnKey {
    /// Whether the change from `previousText` to `text` is a press of Return: one line break, in place of nothing or of the
    /// selected text. A paste that holds a line break brings other characters too.
    static func isPressed(turning previousText: String, into text: String) -> Bool {
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard parts.count == 2 else { return false }
        return parts[0].count + parts[1].count <= previousText.count && previousText.hasPrefix(parts[0]) && previousText.hasSuffix(parts[1])
    }

    /// Pasted text with its line breaks turned into spaces, as a field of one line takes it.
    static func onOneLine(_ text: String) -> String {
        guard text.contains(where: \.isNewline) else { return text }
        return text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}

/// Fades the top edge of a scrolling list where rows lie above what is shown, so a row half shown there reads as scrolled
/// away, not as cut off.
struct PaletteTopEdgeFade: ViewModifier {
    let hasRowsAbove: Bool
    private static let fadeHeight: CGFloat = 14

    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [hasRowsAbove ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.fadeHeight)
                Color.black
            }
        }
    }
}

/// The Cancel button beside the phone's find field: the way out the panel shows, 44 points tall.
struct PaletteCancelButton: View {
    let close: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        Button("Cancel", action: close)
            .font(.body)
            // The vault's accent, as the panel's other controls: the system blue on the glass was 3:1 in light appearance.
            .tint(accent)
            .frame(minHeight: 44)
            // One word on one line at every text size: it wrapped to "Can-cel" at the accessibility sizes.
            .fixedSize()
            .accessibilityLabel("Cancel")
            .accessibilityIdentifier("findCancel")
            .accessibilityShowsLargeContentViewer { Label("Cancel", systemImage: "xmark") }
    }
}
