/**
 * File: KeyboardPanelsView.swift
 * ------------------------------
 * Layer: UI
 * Description: The iPhone's writing panels in the keyboard's place: the Aa panel and the block pad as two pages of one
 *              view that pages sideways, with dots, at the height of the keyboard last shown, or both side by side
 *              where there is room (iPhone Duo open); what the panels show, and the height they take.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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

/// Where the panels have room for both pages at once, each at least as wide as on a phone held upright: iPhone Duo open
/// and sideways, where the fold falls between them, and a phone held sideways. One page stretched over that width put its
/// keys far apart and kept the other page behind a swipe (seen on 2026-12-24).
enum KeyboardPanelArrangement: Equatable {
    case onePage, bothPages

    static let narrowestPage: CGFloat = 360
    /// A page alone keeps to the middle of a wider panel, as on iPhone Duo open and upright.
    static let widestPageAlone: CGFloat = 480

    static func fitting(width: CGFloat) -> KeyboardPanelArrangement { width >= 2 * narrowestPage ? .bothPages : .onePage }
}

#if canImport(UIKit)
import UIKit

/// The panels' view, the text view's input view while one is up: two pages side by side in a view that pages sideways,
/// dots below them, and the keyboard's own background. Swiping or tapping a dot turns the page, and the bar lights the
/// matching button. With room for both pages (`KeyboardPanelArrangement`) nothing turns, there are no dots, and each key
/// is there once.
final class KeyboardPanelsView: UIInputView, UIInputViewAudioFeedback, UIScrollViewDelegate {
    private weak var owner: PhoneKeyboardBar?
    private let pager = UIScrollView()
    private let pageControl = UIPageControl()
    let formatPanel: KeyboardFormatPanel
    let blockPad: KeyboardBlockPad
    private var heightConstraint: NSLayoutConstraint?
    private var pageControlHeight: NSLayoutConstraint?
    private var pagerLeading: NSLayoutConstraint?
    /// The pages' widths: the whole panel's, or half of it.
    private var onePageWidths: [NSLayoutConstraint] = []
    private var bothPagesWidths: [NSLayoutConstraint] = []
    private(set) var shownPage = KeyboardPanelPage.format
    private(set) var arrangement = KeyboardPanelArrangement.onePage

    private static let pageControlHeight: CGFloat = 22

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
        let pageControlHeight = pageControl.heightAnchor.constraint(equalToConstant: Self.pageControlHeight)
        self.pageControlHeight = pageControlHeight
        let pagerLeading = pager.leadingAnchor.constraint(equalTo: leadingAnchor)
        self.pagerLeading = pagerLeading
        var constraints: [NSLayoutConstraint] = [
            heightConstraint,
            pagerLeading, pager.centerXAnchor.constraint(equalTo: centerXAnchor),
            pager.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            pageControl.topAnchor.constraint(equalTo: pager.bottomAnchor),
            pageControl.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageControlHeight,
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
                page.leadingAnchor.constraint(equalTo: previousPage?.trailingAnchor ?? pager.contentLayoutGuide.leadingAnchor),
            ]
            onePageWidths.append(page.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor))
            bothPagesWidths.append(page.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor, multiplier: 0.5))
            previousPage = page
        }
        if let previousPage { constraints.append(previousPage.trailingAnchor.constraint(equalTo: pager.contentLayoutGuide.trailingAnchor)) }
        return constraints + onePageWidths
    }

    private func arrange(_ newArrangement: KeyboardPanelArrangement) {
        guard newArrangement != arrangement else { return }
        arrangement = newArrangement
        let showsBoth = newArrangement == .bothPages
        NSLayoutConstraint.deactivate(showsBoth ? onePageWidths : bothPagesWidths)
        NSLayoutConstraint.activate(showsBoth ? bothPagesWidths : onePageWidths)
        pageControl.isHidden = showsBoth
        pageControlHeight?.constant = showsBoth ? 0 : Self.pageControlHeight
        pager.isScrollEnabled = !showsBoth
        formatPanel.isBesideBlockPad = showsBoth
        showPagesToVoiceOver()
        owner?.lightPanelButtons()
    }

    private var pageOffset: CGPoint {
        CGPoint(x: arrangement == .bothPages ? 0 : CGFloat(shownPage.rawValue) * pager.bounds.width, y: 0)
    }

    private func showPagesToVoiceOver() {
        accessibilityElements = arrangement == .bothPages ? [formatPanel, blockPad] : [shownPage == .format ? formatPanel : blockPad, pageControl]
    }

    /// Turns to a page; the bar's button for it is lit by the owner.
    func show(_ page: KeyboardPanelPage, animated: Bool) {
        shownPage = page
        pageControl.currentPage = page.rawValue
        layoutIfNeeded()
        let offset = pageOffset
        if pager.contentOffset != offset { pager.setContentOffset(offset, animated: animated && !GraphiteMotion.isReduced) }
        showPagesToVoiceOver()
    }

    func update(_ state: KeyboardPanelState) {
        formatPanel.show(state)
        blockPad.show(state)
    }

    override func layoutSubviews() {
        if bounds.width > 0 {
            // A phone held sideways keeps both ends clear of its rounded corners and camera. The same on both sides, so
            // the pages meet at iPhone Duo's fold, whose bars stand on one side only.
            let inset = min(safeAreaInsets.left, safeAreaInsets.right)
            if pagerLeading?.constant != inset { pagerLeading?.constant = inset }
            arrange(.fitting(width: bounds.width - 2 * inset))
        }
        super.layoutSubviews()
        // A new width (the phone turned) keeps the page shown, not the offset.
        let offset = pageOffset
        if !pager.isDragging, !pager.isDecelerating, pager.contentOffset != offset { pager.contentOffset = offset }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0, arrangement == .onePage else { return }
        let index = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
        guard let page = KeyboardPanelPage(rawValue: index), page != shownPage else { return }
        shownPage = page
        pageControl.currentPage = index
        showPagesToVoiceOver()
        owner?.panelsDidTurn(to: page)
    }
}
#endif
