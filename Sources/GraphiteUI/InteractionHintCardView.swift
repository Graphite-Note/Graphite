/**
 * File: InteractionHintCardView.swift
 * -----------------------------------
 * Layer: UI
 * Description: The card of a hint: its title, one sentence and a Got it button, on a material, which VoiceOver
 *              announces, and a recognizer that takes the first touch anywhere as the end of the hint without
 *              ever delaying or cancelling that touch.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A hint's card. It holds no state of its own: `InteractionHints` places it, animates it and removes it.
final class InteractionHintCardView: UIView {
    static let cornerRadius: CGFloat = 16
    static let horizontalPadding: CGFloat = 16
    static let gotItTitle = "Got it"

    let titleLabel = UILabel()
    let messageLabel = UILabel()
    let gotItButton = UIButton(type: .system)
    private let onGotIt: () -> Void

    init(title: String, message: String, onGotIt: @escaping () -> Void) {
        self.onGotIt = onGotIt
        super.init(frame: .zero)
        accessibilityIdentifier = "interactionHintCard"
        layer.cornerRadius = Self.cornerRadius
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 6)
        configureLabels(title: title, message: message)
        configureButton()
        addMaterial(holding: contentStack())
        isAccessibilityElement = false
        accessibilityElements = [titleLabel, messageLabel, gotItButton]
    }

    private func configureLabels(title: String, message: String) {
        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits = .header
        messageLabel.text = message
        messageLabel.font = .preferredFont(forTextStyle: .subheadline)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = .secondaryLabel
        messageLabel.numberOfLines = 0
    }

    private func configureButton() {
        var configuration = UIButton.Configuration.tinted()
        configuration.title = Self.gotItTitle
        configuration.cornerStyle = .capsule
        gotItButton.configuration = configuration
        gotItButton.accessibilityIdentifier = "interactionHintGotIt"
        gotItButton.addAction(UIAction { [weak self] _ in self?.onGotIt() }, for: .touchUpInside)
        gotItButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        gotItButton.setContentHuggingPriority(.required, for: .horizontal)
    }

    private func contentStack() -> UIStackView {
        let buttonRow = UIStackView(arrangedSubviews: [UIView(), gotItButton])
        buttonRow.axis = .horizontal
        let stack = UIStackView(arrangedSubviews: [titleLabel, messageLabel, buttonRow])
        stack.axis = .vertical
        stack.spacing = 6
        stack.setCustomSpacing(10, after: messageLabel)
        return stack
    }

    private func addMaterial(holding stack: UIStackView) {
        let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        material.layer.cornerRadius = Self.cornerRadius
        material.layer.cornerCurve = .continuous
        material.clipsToBounds = true
        material.translatesAutoresizingMaskIntoConstraints = false
        addSubview(material)
        stack.translatesAutoresizingMaskIntoConstraints = false
        material.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            material.topAnchor.constraint(equalTo: topAnchor), material.bottomAnchor.constraint(equalTo: bottomAnchor),
            material.leadingAnchor.constraint(equalTo: leadingAnchor), material.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: material.contentView.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: material.contentView.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: material.contentView.leadingAnchor, constant: Self.horizontalPadding),
            stack.trailingAnchor.constraint(equalTo: material.contentView.trailingAnchor, constant: -Self.horizontalPadding)
        ])
    }

    required init?(coder: NSCoder) { fatalError("InteractionHintCardView is made in code") }

    /// The card's height at `width`.
    func height(atWidth width: CGFloat) -> CGFloat {
        // The labels wrap at the card's inner width, not at their one-line width.
        let textWidth = width - 2 * Self.horizontalPadding
        titleLabel.preferredMaxLayoutWidth = textWidth
        messageLabel.preferredMaxLayoutWidth = textWidth
        return systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
    }

    /// What VoiceOver says when the card appears.
    var announcement: String { [titleLabel.text, messageLabel.text].compactMap { $0 }.joined(separator: ". ") }
}

/// Takes the first touch anywhere in the window, of a finger, the Pencil or a pointer, as the
/// person getting on with their work: the hint goes. It sees the touch and lets it go on, so a
/// Pencil stroke that ends the hint is drawn in full.
final class InteractionHintDismissRecognizer: UIGestureRecognizer {
    private let onTouch: () -> Void

    init(onTouch: @escaping () -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
        allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .pencil, .indirectPointer].map { NSNumber(value: $0.rawValue) }
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
        // Not inside the touch's own delivery: the card's button takes a tap on it first.
        DispatchQueue.main.async { [onTouch] in onTouch() }
    }
}
#endif
