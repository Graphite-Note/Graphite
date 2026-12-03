/**
 * File: KeyboardMathSymbolRow.swift
 * ---------------------------------
 * Layer: UI
 * Description: The Aa panel's row of common maths symbols (a fraction, powers, a root, sums and integrals, relations,
 *              arrows and the Greek letters), which stands in the headings' place while the cursor is in a maths span.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

#if canImport(UIKit)
import UIKit

/// A row of keys that scrolls sideways, one key for each `MathSymbol`, at the size and in the look of the headings' keys it
/// stands in for: plain keys with no fill, their faces at a size of their own. Each key writes its LaTeX into the note
/// (`\alpha`, `\frac{}{}` with the cursor inside the first braces). It fades at its trailing edge while more keys wait.
final class KeyboardMathSymbolRow: UIView, UIScrollViewDelegate {
    private let scrollView = UIScrollView()
    private let keys = UIStackView()
    private let fade = CAGradientLayer()

    /// - Parameter insert: Writes the symbol into the note.
    init(insert: @escaping (MathSymbol) -> Void) {
        super.init(frame: .zero)
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        keys.axis = .horizontal
        keys.spacing = 2
        keys.translatesAutoresizingMaskIntoConstraints = false
        for symbol in MathSymbol.row {
            let key = KeyboardPanelKey(.words(symbol.display, size: 19, weight: .regular), label: symbol.name, shape: .plain) { insert(symbol) }
            key.accessibilityHint = "Writes " + symbol.latex + " in the note."
            key.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            keys.addArrangedSubview(key)
        }
        scrollView.addSubview(keys)
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor), scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor), scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            keys.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            keys.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            keys.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            keys.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer.mask = fade
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateFade()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateFade() }

    /// Soft at the trailing edge while keys wait beyond it, whole once the last key is in view.
    private func updateFade() {
        fade.frame = bounds
        guard bounds.width > 0 else { return }
        let hasMoreKeys = scrollView.contentOffset.x + scrollView.bounds.width < scrollView.contentSize.width - 1
        let fadeWidth = min(32 / bounds.width, 0.3)
        fade.locations = hasMoreKeys ? [0, NSNumber(value: 1 - fadeWidth), 1] : [0, 1, 1]
    }
}
#endif
