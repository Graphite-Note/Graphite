/**
 * File: KeyboardDirectionPad.swift
 * --------------------------------
 * Layer: UI
 * Description: The block pad's four-way pads, drawn as Obsidian 1.16 draws them: a cursor pad that is one soft cross
 *              with chevrons, and a line pad of four rounded keys that move and indent lines; every arrow repeats
 *              while held.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// Four arrows on a three-by-three grid of key-sized cells. As a soft cross (the cursor, and in selection mode both
/// edges of the selection) the arrows are chevrons on one shape with deeply rounded inner corners, and an arrow that
/// cannot move only fades its chevron. As separate keys (the line moves, a table's rows and columns) each arrow is a
/// rounded key of its own, faded whole where it cannot apply.
final class KeyboardDirectionPad: UIView {
    enum Style: Equatable {
        case softCross
        case separateKeys(symbols: [TextMoveDirection: String])
    }

    static let chevrons: [TextMoveDirection: String] = [.up: "chevron.up", .down: "chevron.down", .left: "chevron.left", .right: "chevron.right"]
    static let lineMoveSymbols: [TextMoveDirection: String] = [.up: "arrow.up.to.line", .down: "arrow.down.to.line",
                                                               .left: "arrow.left.to.line", .right: "arrow.right.to.line"]

    private(set) var keys: [TextMoveDirection: KeyboardPanelKey] = [:]
    private(set) var style: Style
    private let crossShape = CAShapeLayer()

    init(style: Style, labels: [TextMoveDirection: String], move: @escaping (TextMoveDirection) -> Void) {
        self.style = style
        super.init(frame: .zero)
        layer.addSublayer(crossShape)
        for direction in TextMoveDirection.allCases {
            let key = KeyboardPanelKey(.symbol(Self.chevrons[direction] ?? ""), label: labels[direction] ?? "", shape: .padArm,
                                       repeatsWhileHeld: true) { move(direction) }
            key.translatesAutoresizingMaskIntoConstraints = true
            keys[direction] = key
            addSubview(key)
        }
        accessibilityElements = [TextMoveDirection.up, .left, .right, .down].compactMap { direction in keys[direction] }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (pad: KeyboardDirectionPad, _) in pad.setNeedsLayout() }
        applyStyle()
    }

    required init?(coder: NSCoder) { nil }

    /// The pad's look for its use: a soft cross of chevrons, or keys of their own with `symbols`.
    func setStyle(_ newStyle: Style) {
        guard newStyle != style else { return }
        style = newStyle
        applyStyle()
        setNeedsLayout()
    }

    /// Names the arrows again, for the pad's other use (a table's rows and columns, a selection's edge).
    func relabel(_ labels: [TextMoveDirection: String]) {
        for (direction, key) in keys {
            key.accessibilityLabel = labels[direction]
            key.largeContentTitle = labels[direction]
        }
    }

    private func applyStyle() {
        let symbols: [TextMoveDirection: String]
        switch style {
        case .softCross: symbols = Self.chevrons
        case .separateKeys(let keySymbols): symbols = keySymbols
        }
        for (direction, key) in keys {
            key.shape = style == .softCross ? .padArm : .rounded
            key.setSymbol(symbols[direction] ?? "")
        }
        crossShape.isHidden = style != .softCross
    }

    /// The pad's side: three cells of `cell` points.
    var cell: CGFloat { min(bounds.width, bounds.height) / 3 }

    override func layoutSubviews() {
        super.layoutSubviews()
        let cell = self.cell
        let origin = CGPoint(x: bounds.midX - cell * 1.5, y: bounds.midY - cell * 1.5)
        let cells: [TextMoveDirection: CGPoint] = [.up: CGPoint(x: 1, y: 0), .down: CGPoint(x: 1, y: 2),
                                                   .left: CGPoint(x: 0, y: 1), .right: CGPoint(x: 2, y: 1)]
        for (direction, place) in cells {
            keys[direction]?.frame = CGRect(x: origin.x + place.x * cell, y: origin.y + place.y * cell, width: cell, height: cell)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        crossShape.frame = CGRect(origin: origin, size: CGSize(width: cell * 3, height: cell * 3))
        crossShape.path = Self.softCrossPath(arm: cell).cgPath
        crossShape.fillColor = KeyboardPanelColors.key.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -KeyboardPanelMetrics.touchMargin, dy: -KeyboardPanelMetrics.touchMargin).contains(point)
    }

    /// A cross of arms `arm` wide on a square three arms wide: the arms' ends rounded, and the corners where two arms
    /// meet rounded inwards, so the cross reads as one soft shape.
    static func softCrossPath(arm: CGFloat) -> UIBezierPath {
        let end = arm * 0.42, inner = arm * 0.5
        let path = UIBezierPath()
        // Around the cross clockwise, starting at the top arm's left end. Each arm's end turns outwards; each
        // meeting of two arms turns inwards.
        path.move(to: CGPoint(x: arm + end, y: 0))
        path.addLine(to: CGPoint(x: 2 * arm - end, y: 0))
        path.addArc(withCenter: CGPoint(x: 2 * arm - end, y: end), radius: end, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addArc(withCenter: CGPoint(x: 2 * arm + inner, y: arm - inner), radius: inner, startAngle: .pi, endAngle: .pi / 2, clockwise: false)
        path.addArc(withCenter: CGPoint(x: 3 * arm - end, y: arm + end), radius: end, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addArc(withCenter: CGPoint(x: 3 * arm - end, y: 2 * arm - end), radius: end, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addArc(withCenter: CGPoint(x: 2 * arm + inner, y: 2 * arm + inner), radius: inner, startAngle: -.pi / 2, endAngle: -.pi, clockwise: false)
        path.addArc(withCenter: CGPoint(x: 2 * arm - end, y: 3 * arm - end), radius: end, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addArc(withCenter: CGPoint(x: arm + end, y: 3 * arm - end), radius: end, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addArc(withCenter: CGPoint(x: arm - inner, y: 2 * arm + inner), radius: inner, startAngle: 0, endAngle: -.pi / 2, clockwise: false)
        path.addArc(withCenter: CGPoint(x: end, y: 2 * arm - end), radius: end, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addArc(withCenter: CGPoint(x: end, y: arm + end), radius: end, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        path.addArc(withCenter: CGPoint(x: arm - inner, y: arm - inner), radius: inner, startAngle: .pi / 2, endAngle: 0, clockwise: false)
        path.addArc(withCenter: CGPoint(x: arm + end, y: end), radius: end, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        path.close()
        return path
    }
}
#endif
