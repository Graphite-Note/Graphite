/**
 * File: PDFCapsuleHint.swift
 * --------------------------
 * Layer: UI
 * Description: A short line in a capsule over the pages of a PDF, which takes no touches: what a pull adds, or how far
 *              the pages are zoomed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit

/// A symbol and a line of text in a capsule. What it says is set by the views made from it.
class PDFCapsuleHint: UIVisualEffectView {
    let symbolView = UIImageView()
    let label = UILabel()
    /// The symbol and the words in a line, which a view made from this may add words to.
    let row = UIStackView()

    init() {
        super.init(effect: UIBlurEffect(style: .systemThickMaterial))
        isUserInteractionEnabled = false
        clipsToBounds = true
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .callout)
        symbolView.tintColor = .label
        label.font = .preferredFont(forTextStyle: .callout)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        row.addArrangedSubview(symbolView)
        row.addArrangedSubview(label)
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var title: String? { label.text }

    /// Sizes the capsule for its text, around `center` in its superview.
    func place(at center: CGPoint, size: CGSize) {
        frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height).integral
    }

    var fittingSize: CGSize { systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}
#endif
