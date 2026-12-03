/**
 * File: KeyboardPanelKeys.swift
 * -----------------------------
 * Layer: UI
 * Description: The keys of the iPhone's writing panels, at Obsidian's proportions: small keys with regular-weight
 *              symbols, a soft grey fill where their mark or block applies, faded where they cannot apply, gathered in
 *              capsules with hairlines between them, and the rows that share a panel's width.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// What a key shows: an SF Symbol, or a few words for what has no symbol (H2, Body, Select All).
enum KeyboardPanelKeyFace {
    case symbol(String)
    case words(String, size: CGFloat, weight: UIFont.Weight)
}

/// The panels' sizes, after Obsidian 1.16's: 40-point keys with 16-point symbols, 11 points between rows, 14 points from
/// the screen's edges. Symbols and words grow with the text size up to Extra Extra Large, so the panels keep their
/// proportions at the largest sizes.
@MainActor
enum KeyboardPanelMetrics {
    static let keyHeight: CGFloat = 40
    static let rowGap: CGFloat = 11
    static let sideInset: CGFloat = 14
    static let symbolSize: CGFloat = 16
    /// A key answers a touch up to this far outside its edges, so a 40-point key takes touches in a 44-point square.
    static let touchMargin: CGFloat = 2

    /// `size` at the person's text size, no larger than at Extra Extra Large.
    static func scaled(_ size: CGFloat) -> CGFloat {
        let largest = UIFontMetrics.default.scaledValue(for: size, compatibleWith: UITraitCollection(preferredContentSizeCategory: .extraExtraLarge))
        return min(UIFontMetrics.default.scaledValue(for: size), largest)
    }

    static func symbolConfiguration(size: CGFloat = symbolSize) -> UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(pointSize: scaled(size), weight: .regular)
    }

    static func font(size: CGFloat, weight: UIFont.Weight) -> UIFont { .systemFont(ofSize: scaled(size), weight: weight) }
}

/// One key of a panel. Its look follows its shape: a key inside a group or a key of its own draws the key's white (in
/// dark, grey) fill, faded while disabled; a plain key (the headings) draws a fill only while it applies; a pad's arm
/// draws none, the pad's shape being its fill. A key whose mark or block applies sits on a soft grey fill. An arrow of a
/// pad repeats while held: once at the touch, again after `repeatDelay`, then every `repeatInterval` until let go.
final class KeyboardPanelKey: UIButton {
    enum Shape {
        case inGroup, plain, round, rounded, padArm
    }

    static let repeatDelay: TimeInterval = 0.4
    static let repeatInterval: TimeInterval = 0.08

    var shape: Shape {
        didSet { if shape != oldValue { setNeedsUpdateConfiguration() } }
    }
    /// The symbol's colour while the key is enabled and does not apply (the drawing key's accent); nil for the label's.
    var tint: UIColor? {
        didSet { setNeedsUpdateConfiguration() }
    }
    private let action: () -> Void
    private let repeatsWhileHeld: Bool
    private var repeatTimer: Timer?

    /// The key's mark or block applies at the cursor.
    var isApplied = false {
        didSet { if isApplied != oldValue { isSelected = isApplied; setNeedsUpdateConfiguration() } }
    }

    init(_ face: KeyboardPanelKeyFace, label: String, shape: Shape, repeatsWhileHeld: Bool = false, action: @escaping () -> Void) {
        self.shape = shape
        self.action = action
        self.repeatsWhileHeld = repeatsWhileHeld
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4)
        switch face {
        case .symbol(let name):
            configuration.image = UIImage(systemName: name, withConfiguration: KeyboardPanelMetrics.symbolConfiguration())
        case .words(let words, let size, let weight):
            var title = AttributedString(words)
            title.font = KeyboardPanelMetrics.font(size: size, weight: weight)
            configuration.attributedTitle = title
            configuration.titleLineBreakMode = .byClipping
        }
        self.configuration = configuration
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.5
        accessibilityLabel = label
        largeContentTitle = label
        showsLargeContentViewer = true
        scalesLargeContentImage = true
        translatesAutoresizingMaskIntoConstraints = false
        configurationUpdateHandler = { button in (button as? KeyboardPanelKey)?.updateLook() }
        if repeatsWhileHeld {
            addTarget(self, action: #selector(beginRepeating), for: .touchDown)
            for event: UIControl.Event in [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit] {
                addTarget(self, action: #selector(endRepeating), for: event)
            }
        } else {
            addAction(UIAction { [action] _ in action() }, for: .primaryActionTriggered)
        }
    }

    required init?(coder: NSCoder) { nil }

    /// Changes a key's words, keeping their font, and names the key after them.
    func setWords(_ words: String) {
        guard let title = configuration?.attributedTitle, String(title.characters) != words else { return }
        var newTitle = AttributedString(words)
        newTitle.font = title.font
        configuration?.attributedTitle = newTitle
        accessibilityLabel = words
        largeContentTitle = words
    }

    /// Changes a key's symbol (a pad's arrows, which are chevrons in one use and line moves in another).
    func setSymbol(_ name: String) {
        configuration?.image = UIImage(systemName: name, withConfiguration: KeyboardPanelMetrics.symbolConfiguration())
        setNeedsUpdateConfiguration()
    }

    /// VoiceOver's double tap runs the key once, also for an arrow that repeats while held.
    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        guard repeatsWhileHeld else { return super.accessibilityActivate() }
        action()
        return true
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -KeyboardPanelMetrics.touchMargin, dy: -KeyboardPanelMetrics.touchMargin).contains(point)
    }

    private func updateLook() {
        guard var configuration else { return }
        let foreground: UIColor
        if !isEnabled {
            foreground = .tertiaryLabel
        } else if isApplied {
            foreground = KeyboardPanelColors.filledForeground
        } else {
            foreground = tint ?? .label
        }
        KeyboardPanelColors.paint(&configuration, foreground: foreground)
        configuration.cornerStyle = shape == .plain || shape == .round ? .capsule : .fixed
        var background = configuration.background
        // A key in a group is cut to the group's capsule; a pad's key is a rounded square.
        background.cornerRadius = shape == .inGroup ? 0 : bounds.height * 0.42
        if isApplied {
            background.backgroundColor = KeyboardPanelColors.filled
        } else if isHighlighted {
            background.backgroundColor = KeyboardPanelColors.pressed
        } else {
            switch shape {
            case .plain, .padArm: background.backgroundColor = .clear
            case .inGroup, .round, .rounded: background.backgroundColor = isEnabled ? KeyboardPanelColors.key : KeyboardPanelColors.fadedKey
            }
        }
        configuration.background = background
        self.configuration = configuration
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The rounded keys' corners follow their height.
        if shape == .rounded || shape == .padArm, abs((configuration?.background.cornerRadius ?? 0) - bounds.height * 0.42) > 0.5 {
            setNeedsUpdateConfiguration()
        }
    }

    @objc private func beginRepeating() {
        action()
        repeatTimer?.invalidate()
        let timer = Timer(timeInterval: Self.repeatDelay, target: self, selector: #selector(startRepeatingFast), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    @objc private func startRepeatingFast() {
        guard isTracking, isEnabled else { return endRepeating() }
        action()
        let timer = Timer(timeInterval: Self.repeatInterval, target: self, selector: #selector(repeatOnce), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    @objc private func repeatOnce() {
        guard isTracking, isEnabled else { return endRepeating() }
        action()
    }

    @objc private func endRepeating() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    override func removeFromSuperview() {
        endRepeating()
        super.removeFromSuperview()
    }
}

/// The colours of the panels' keys, as the keyboard draws its own on its background in light and dark.
@MainActor
enum KeyboardPanelColors {
    /// Opaque in dark as in light: the arrow pads are keys that overlap, and a see-through grey showed every overlap
    /// darker (seen in the simulator, 2026-12-03).
    static let key = UIColor { traits in traits.userInterfaceStyle == .dark ? UIColor(white: 0.36, alpha: 1) : .white }
    /// A disabled key: the key's fill faded into the keyboard's background.
    static let fadedKey = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.36, alpha: 0.4) : UIColor(white: 1, alpha: 0.45)
    }
    static let pressed = UIColor { traits in traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 0, alpha: 0.12) }
    /// What applies at the cursor: a soft dark grey in light, a light grey in dark, as Obsidian fills the line's level.
    static let filled = UIColor { traits in traits.userInterfaceStyle == .dark ? UIColor(white: 0.84, alpha: 1) : UIColor(white: 0.42, alpha: 1) }
    static let filledForeground = UIColor { traits in traits.userInterfaceStyle == .dark ? .black : .white }

    /// Draws a key's symbol and words in `foreground` as given: a template symbol inside the bar's glass is recoloured
    /// to suit the glass, which drew a lit button's symbol dark on its dark fill.
    static func paint(_ configuration: inout UIButton.Configuration, foreground: UIColor) {
        configuration.baseForegroundColor = foreground
        configuration.image = configuration.image?.withTintColor(foreground, renderingMode: .alwaysOriginal)
        configuration.attributedTitle?.foregroundColor = foreground
    }
}

/// Keys side by side in one capsule, as the panels gather related marks and blocks, with a hairline between keys. Each
/// key draws its own fill, so a disabled one fades alone.
final class KeyboardPanelGroup: UIView {
    private(set) var keys: [UIButton]
    private let row = UIStackView()

    init(_ keys: [UIButton]) {
        self.keys = keys
        super.init(frame: .zero)
        layer.cornerCurve = .continuous
        clipsToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
        row.axis = .horizontal
        row.alignment = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for (index, key) in keys.enumerated() {
            if index > 0 { row.addArrangedSubview(Self.hairline()) }
            row.addArrangedSubview(key)
            if index > 0 { key.widthAnchor.constraint(equalTo: keys[0].widthAnchor).isActive = true }
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -KeyboardPanelMetrics.touchMargin, dy: -KeyboardPanelMetrics.touchMargin).contains(point)
    }

    private static func hairline() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: 1 / 3).isActive = true
        return line
    }
}

/// A row of a panel: its parts share the row's width by weight (a group of four keys takes twice what a group of two
/// takes), a round key is as wide as it is high, and the parts stand `spacing` apart.
@MainActor
enum KeyboardPanelRow {
    enum Part {
        case weighted(UIView, weight: CGFloat)
        case square(UIView)
    }

    /// Between groups, as Obsidian sets its groups apart.
    static let spacing: CGFloat = 22

    static func make(_ parts: [Part], spacing: CGFloat = spacing) -> UIStackView {
        let row = KeyboardPanelRowStack()
        row.axis = .horizontal
        row.spacing = spacing
        row.alignment = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        var firstWeighted: (view: UIView, weight: CGFloat)?
        for part in parts {
            switch part {
            case .weighted(let view, let weight):
                row.addArrangedSubview(view)
                if let firstWeighted {
                    view.widthAnchor.constraint(equalTo: firstWeighted.view.widthAnchor, multiplier: weight / firstWeighted.weight).isActive = true
                } else {
                    firstWeighted = (view, weight)
                }
            case .square(let view):
                row.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: view.heightAnchor).isActive = true
            }
        }
        return row
    }
}

/// A panel's row, which passes on touches just outside its edges to the keys that take them.
final class KeyboardPanelRowStack: UIStackView {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -KeyboardPanelMetrics.touchMargin, dy: -KeyboardPanelMetrics.touchMargin).contains(point)
    }
}
#endif
