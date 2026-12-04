/**
 * File: TouchUndoBanner.swift
 * ---------------------------
 * Layer: UI
 * Description: The short banner that names a step taken by touch ("Undo Drawing", "Redo", "Nothing to Undo") near
 *              the top of the pane it was taken in, with the toolbar's own Undo or Redo symbol.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit

/// A tap with fingers has nothing on screen to press, so the step it took is named where the
/// eye is, for a moment: it comes in with the control spring, stays, and fades. VoiceOver hears it.
@MainActor
enum TouchUndoBanner {
    static let accessibilityIdentifier = "touchUndoBanner"
    /// How long the banner stays before it fades, in seconds.
    static let shownSeconds: TimeInterval = 0.9
    /// How far below the top of the pane's visible part the banner sits, in points.
    private static let topMargin: CGFloat = 16
    /// How much smaller the banner starts, growing to its size as it comes in.
    private static let arrivingScale: CGFloat = 0.9

    /// Shows the banner over a pane, replacing one still shown in its window.
    static func show(_ title: String, symbolName: String, over paneView: UIView) {
        guard let window = paneView.window else { return }
        for shown in window.subviews where shown.accessibilityIdentifier == accessibilityIdentifier {
            NSObject.cancelPreviousPerformRequests(withTarget: shown)
            shown.removeFromSuperview()
        }
        let banner = TouchUndoBannerView(title: title, symbolName: symbolName)
        window.addSubview(banner)
        let size = banner.contentView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let paneFrame = paneView.convert(paneView.bounds, to: window).intersection(window.bounds.inset(by: window.safeAreaInsets))
        let visibleFrame = paneFrame.isNull ? window.bounds.inset(by: window.safeAreaInsets) : paneFrame
        banner.frame = CGRect(x: visibleFrame.midX - size.width / 2, y: visibleFrame.minY + topMargin, width: size.width, height: size.height)
        UIAccessibility.post(notification: .announcement, argument: title)
        let isReduced = GraphiteMotion.isReduced
        banner.alpha = 0
        if !isReduced { banner.transform = CGAffineTransform(scaleX: arrivingScale, y: arrivingScale) }
        UIView.animate(GraphiteMotion.spring(for: .control)) {
            banner.alpha = 1
            banner.transform = .identity
        }
        // A run loop timer of the banner's own: it goes with the banner when a newer one replaces it.
        banner.perform(#selector(TouchUndoBannerView.fadeAway), with: nil, afterDelay: shownSeconds)
    }
}

/// The banner itself: a capsule of the system's material with the symbol and the words.
final class TouchUndoBannerView: UIVisualEffectView {
    init(title: String, symbolName: String) {
        super.init(effect: UIBlurEffect(style: .systemThickMaterial))
        accessibilityIdentifier = TouchUndoBanner.accessibilityIdentifier
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = title
        clipsToBounds = true
        layer.cornerCurve = .continuous
        let symbol = UIImageView(image: UIImage(systemName: symbolName, withConfiguration: UIImage.SymbolConfiguration(textStyle: .headline)))
        symbol.tintColor = .label
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        let row = UIStackView(arrangedSubviews: [symbol, label])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
        let height = row.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height + 20
        layer.cornerRadius = height / 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("TouchUndoBannerView is created in code.") }

    /// Fades with the control spring and leaves the window.
    @objc func fadeAway() {
        UIView.animate(GraphiteMotion.spring(for: .control)) {
            self.alpha = 0
        } completion: {
            self.removeFromSuperview()
        }
    }
}
#endif
