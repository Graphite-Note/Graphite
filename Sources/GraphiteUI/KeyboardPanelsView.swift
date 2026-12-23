/**
 * File: KeyboardPanelsView.swift
 * ------------------------------
 * Layer: UI
 * Description: The iPhone's writing panels in the keyboard's place: the Aa panel and the block pad as two pages of one
 *              view that pages sideways, with dots, at the height of the keyboard last shown; what the panels show,
 *              and the height they take.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The two pages of the panels, in their order: the Aa panel, then the block pad.
enum KeyboardPanelPage: Int, CaseIterable {
    case format, blocks

    var title: String {
        switch self {
        case .format: "Format"
        case .blocks: "Blocks"
        }
    }
}

/// What the panels show: the selection's marks, block and moves, whether selection mode is on, and the table commands
/// that apply in the cell at the cursor.
struct KeyboardPanelState: Equatable {
    var selection = KeyboardBarSelectionState.empty
    var isSelectionMode = false
    /// The selection is still the block Select Block selected, so the next tap selects the whole note.
    var selectsAllNext = false
    /// The table commands that can apply in the cell at the cursor, and the ones already chosen (a column's alignment).
    var availableTableCommands: Set<TableCellCommand> = []
    var chosenTableCommands: Set<TableCellCommand> = []
}

/// The height of the panels: the keyboard's, measured from the last frame the keyboard reported without the bar above
/// it, so the note keeps its room and does not move. With no keyboard seen yet, or a hardware keyboard showing only the
/// bar, the panels take the height of the iPhone's keyboard held upright, or sideways when the phone is. A height measured
/// before the phone was turned is not used: the upright keyboard's would leave no room for the note on a phone held sideways.
enum KeyboardPanelHeight {
    static let fallback: CGFloat = 336
    static let sidewaysFallback: CGFloat = 200
    /// Below this, the frame reported is the bar alone (a hardware keyboard), not a keyboard.
    static let smallestKeyboard: CGFloat = 150

    /// - Parameter keyboardFrame: The size of the last keyboard seen, the bar included.
    /// - Parameter width: The width the panels have now, 0 while it is not known.
    static func height(keyboardFrame: CGSize?, barHeight: CGFloat, width: CGFloat, isSideways: Bool) -> CGFloat {
        guard let keyboardFrame, keyboardFrame.height - barHeight >= smallestKeyboard,
              width == 0 || abs(keyboardFrame.width - width) < 100 else { return isSideways ? sidewaysFallback : fallback }
        return keyboardFrame.height - barHeight
    }
}

#if canImport(UIKit)
import UIKit

/// The panels' view, the text view's input view while one is up: two pages side by side in a view that pages sideways,
/// dots below them, and the keyboard's own background. Swiping or tapping a dot turns the page, and the bar lights the
/// matching button.
final class KeyboardPanelsView: UIInputView, UIInputViewAudioFeedback, UIScrollViewDelegate {
    private weak var owner: PhoneKeyboardBar?
    private let pager = UIScrollView()
    private let pageControl = UIPageControl()
    let formatPanel: KeyboardFormatPanel
    let blockPad: KeyboardBlockPad
    private var heightConstraint: NSLayoutConstraint?
    private(set) var shownPage = KeyboardPanelPage.format

    var enableInputClicksWhenVisible: Bool { true }

    init(owner: PhoneKeyboardBar, height: CGFloat) {
        self.owner = owner
        formatPanel = KeyboardFormatPanel(owner: owner)
        blockPad = KeyboardBlockPad(owner: owner)
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = .flexibleWidth
        // Symbols and words grow with the text size up to Extra Extra Large (`KeyboardPanelMetrics`), so the panels keep
        // their proportions.
        maximumContentSizeCategory = .extraExtraLarge
        buildPages()
        setHeight(height)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: heightConstraint?.constant ?? KeyboardPanelHeight.fallback) }

    func setHeight(_ height: CGFloat) {
        guard heightConstraint?.constant != height else { return }
        heightConstraint?.constant = height
        invalidateIntrinsicContentSize()
    }

    private func buildPages() {
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.delegate = self
        pager.translatesAutoresizingMaskIntoConstraints = false
        pageControl.numberOfPages = KeyboardPanelPage.allCases.count
        pageControl.currentPageIndicatorTintColor = .label
        pageControl.pageIndicatorTintColor = .tertiaryLabel
        pageControl.translatesAutoresizingMaskIntoConstraints = false
        pageControl.addAction(UIAction { [weak self] _ in
            guard let self, let page = KeyboardPanelPage(rawValue: pageControl.currentPage) else { return }
            show(page, animated: true)
            owner?.panelsDidTurn(to: page)
        }, for: .valueChanged)
        addSubview(pager)
        addSubview(pageControl)
        let heightConstraint = heightAnchor.constraint(equalToConstant: KeyboardPanelHeight.fallback)
        self.heightConstraint = heightConstraint
        var constraints: [NSLayoutConstraint] = [
            heightConstraint,
            pager.leadingAnchor.constraint(equalTo: leadingAnchor), pager.trailingAnchor.constraint(equalTo: trailingAnchor),
            pager.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            pageControl.topAnchor.constraint(equalTo: pager.bottomAnchor),
            pageControl.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageControl.heightAnchor.constraint(equalToConstant: 22),
            pageControl.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -2),
        ]
        constraints += pageConstraints()
        NSLayoutConstraint.activate(constraints)
    }

    /// The pages side by side in the pager, each as large as the pager's frame.
    private func pageConstraints() -> [NSLayoutConstraint] {
        var constraints: [NSLayoutConstraint] = []
        var previousPage: UIView?
        for page in [formatPanel, blockPad] as [UIView] {
            page.translatesAutoresizingMaskIntoConstraints = false
            pager.addSubview(page)
            constraints += [
                page.topAnchor.constraint(equalTo: pager.contentLayoutGuide.topAnchor),
                page.bottomAnchor.constraint(equalTo: pager.contentLayoutGuide.bottomAnchor),
                page.heightAnchor.constraint(equalTo: pager.frameLayoutGuide.heightAnchor),
                page.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor),
                page.leadingAnchor.constraint(equalTo: previousPage?.trailingAnchor ?? pager.contentLayoutGuide.leadingAnchor),
            ]
            previousPage = page
        }
        if let previousPage { constraints.append(previousPage.trailingAnchor.constraint(equalTo: pager.contentLayoutGuide.trailingAnchor)) }
        return constraints
    }

    /// Turns to a page; the bar's button for it is lit by the owner.
    func show(_ page: KeyboardPanelPage, animated: Bool) {
        shownPage = page
        pageControl.currentPage = page.rawValue
        layoutIfNeeded()
        let offset = CGPoint(x: CGFloat(page.rawValue) * pager.bounds.width, y: 0)
        if pager.contentOffset != offset { pager.setContentOffset(offset, animated: animated && !GraphiteMotion.isReduced) }
        accessibilityElements = [page == .format ? formatPanel : blockPad, pageControl]
    }

    func update(_ state: KeyboardPanelState) {
        formatPanel.show(state)
        blockPad.show(state)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A new width (the phone turned) keeps the page shown, not the offset.
        let offset = CGPoint(x: CGFloat(shownPage.rawValue) * pager.bounds.width, y: 0)
        if !pager.isDragging, !pager.isDecelerating, pager.contentOffset != offset { pager.contentOffset = offset }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        let index = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
        guard let page = KeyboardPanelPage(rawValue: index), page != shownPage else { return }
        shownPage = page
        pageControl.currentPage = index
        accessibilityElements = [page == .format ? formatPanel : blockPad, pageControl]
        owner?.panelsDidTurn(to: page)
    }
}
#endif
