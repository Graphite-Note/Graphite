/**
 * File: ControlExplanationBubble.swift
 * ------------------------------------
 * Layer: UI
 * Description: The bubble a long press on a button shows: the button's name and one sentence, on a material, with an
 *              arrow at the button, laid out by `ControlExplanationPlacement`.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

#if canImport(UIKit)
import UIKit

/// A bubble with an arrow. It holds no state: `ControlExplanations` places it, fills it and removes it.
final class ControlExplanationBubble: UIView {
    static let cornerRadius: CGFloat = 14
    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 10

    let titleLabel = UILabel()
    let detailLabel = UILabel()
    private let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    private let stack: UIStackView
    private let shape = CAShapeLayer()
    /// A hairline around the bubble, as the system's popovers have: on a white page the material alone hardly showed.
    private let edge = CAShapeLayer()
    private(set) var layout = ControlExplanationPlacement.Layout(frame: .zero, pointsUp: true, arrowMidX: 0)

    override init(frame: CGRect) {
        stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        super.init(frame: frame)
        accessibilityIdentifier = "controlExplanationBubble"
        isUserInteractionEnabled = false
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        stack.axis = .vertical
        stack.spacing = 3
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 6)
        material.layer.mask = shape
        addSubview(material)
        material.contentView.addSubview(stack)
        edge.fillColor = nil
        edge.lineWidth = 1 / max(1, traitCollection.displayScale)
        layer.addSublayer(edge)
    }

    required init?(coder: NSCoder) { fatalError("ControlExplanationBubble is made in code") }

    /// Fills the bubble with `explanation` and lays it out beside `anchor`, in the window's coordinates.
    func show(_ explanation: ControlExplanation, anchor: CGRect, safeArea: CGRect) {
        titleLabel.text = explanation.title
        detailLabel.text = explanation.detail
        let width = ControlExplanationPlacement.width(in: safeArea)
        let textWidth = width - 2 * Self.horizontalPadding
        titleLabel.preferredMaxLayoutWidth = textWidth
        detailLabel.preferredMaxLayoutWidth = textWidth
        let textSize = stack.systemLayoutSizeFitting(CGSize(width: textWidth, height: UIView.layoutFittingCompressedSize.height),
                                                     withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        // As wide as the words need, so a short sentence does not float in a wide bubble.
        let fittedWidth = min(width, max(textSize.width, Self.longestLineWidth(of: [titleLabel, detailLabel], within: textWidth)) + 2 * Self.horizontalPadding)
        let bodySize = CGSize(width: fittedWidth, height: textSize.height + 2 * Self.verticalPadding)
        layout = ControlExplanationPlacement.layout(bodySize: bodySize, anchor: anchor, safeArea: safeArea)
        transform = .identity
        frame = layout.frame
        setNeedsLayout()
        layoutIfNeeded()
    }

    private static func longestLineWidth(of labels: [UILabel], within width: CGFloat) -> CGFloat {
        labels.map { label in ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).width) }.max() ?? width
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        material.frame = bounds
        let arrowHeight = ControlExplanationPlacement.arrowHeight
        let body = CGRect(x: 0, y: layout.pointsUp ? arrowHeight : 0, width: bounds.width, height: bounds.height - arrowHeight)
        stack.frame = body.insetBy(dx: Self.horizontalPadding, dy: Self.verticalPadding)
        let path = Self.outline(body: body, pointsUp: layout.pointsUp, arrowMidX: layout.arrowMidX)
        shape.path = path
        layer.shadowPath = path
        edge.path = path
        // Resolved here, where the bubble's light or dark appearance is known.
        edge.strokeColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    /// The rounded body and the arrow, as one outline.
    static func outline(body: CGRect, pointsUp: Bool, arrowMidX: CGFloat) -> CGPath {
        let path = UIBezierPath(roundedRect: body, cornerRadius: cornerRadius)
        let halfWidth = ControlExplanationPlacement.arrowHalfWidth
        let arrow = UIBezierPath()
        let baseY = pointsUp ? body.minY + 0.5 : body.maxY - 0.5
        let tipY = pointsUp ? body.minY - ControlExplanationPlacement.arrowHeight : body.maxY + ControlExplanationPlacement.arrowHeight
        arrow.move(to: CGPoint(x: arrowMidX - halfWidth, y: baseY))
        arrow.addLine(to: CGPoint(x: arrowMidX, y: tipY))
        arrow.addLine(to: CGPoint(x: arrowMidX + halfWidth, y: baseY))
        arrow.close()
        path.append(arrow)
        return path.cgPath
    }

    /// What VoiceOver says when the bubble appears.
    var announcement: String { [titleLabel.text, detailLabel.text].compactMap { $0 }.joined(separator: ". ") }
}
#endif
