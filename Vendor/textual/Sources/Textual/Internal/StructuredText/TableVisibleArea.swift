/**
 * File: TableVisibleArea.swift
 * ----------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: tells a table that makes its rows on demand which part of it can be seen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI

// MARK: - Overview
//
// A table may scroll in a scroll view of SwiftUI or in one of the system's text views, whose scrolling
// SwiftUI does not know of. A platform view as large as the table sees both: it follows the scroll
// views it is in, and works out from them which part of itself they show. Only the height counts, as
// a row is made whole.
//
// A view that is moved inside its scroll view hears nothing of it. SwiftUI tells of the moves it makes
// itself (`TableRowsOnDemand`); a host that moves the view a text is in says so with
// `StructuredText.tablesMoved(in:)`.

#if canImport(UIKit)
  typealias TableVisibleAreaPlatformView = UIView
#elseif canImport(AppKit)
  typealias TableVisibleAreaPlatformView = NSView
#endif

#if (canImport(UIKit) && !os(watchOS)) || canImport(AppKit)
  extension StructuredText {
    #if canImport(UIKit)
      /// Graphite addition: tells the big tables inside `view` that it was moved, so that they make the rows
      /// that can be seen now.
      @MainActor public static func tablesMoved(in view: UIView) { TableVisibleAreaView.areaMayHaveChanged(in: view) }
    #else
      /// Graphite addition: tells the big tables inside `view` that it was moved, so that they make the rows
      /// that can be seen now.
      @MainActor public static func tablesMoved(in view: NSView) { TableVisibleAreaView.areaMayHaveChanged(in: view) }
    #endif

    final class TableVisibleAreaView: TableVisibleAreaPlatformView {
      private static let all = NSHashTable<TableVisibleAreaView>.weakObjects()

      let rows: TableRows
      private var isUpdateAhead = false
      #if canImport(UIKit)
        private var scrollObservations: [NSKeyValueObservation] = []
      #endif

      init(rows: TableRows) {
        self.rows = rows
        super.init(frame: .zero)
        Self.all.add(self)
        #if canImport(UIKit)
          isUserInteractionEnabled = false
          backgroundColor = .clear
        #endif
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

      fileprivate static func areaMayHaveChanged(in view: TableVisibleAreaPlatformView) {
        for area in all.allObjects where area.isDescendant(of: view) { area.update() }
      }

      private var superviews: some Sequence<TableVisibleAreaPlatformView> {
        sequence(first: self as TableVisibleAreaPlatformView) { view in view.superview }.dropFirst()
      }

      /// Tells the table which part of it shows. Not to be called while SwiftUI updates its views.
      func update() {
        guard let window else { return }
        var visible = bounds
        let scrollAreas = superviews.compactMap { view in view as? TableScrollArea }
        for scrollArea in scrollAreas {
          visible = Self.part(of: visible, betweenTheEdgesOf: convert(scrollArea.bounds, from: scrollArea))
        }
        // In a scroll view, the window is not asked: a card of a canvas is magnified by SwiftUI, which AppKit knows
        // nothing of, so it takes the card to lie elsewhere in the window.
        if scrollAreas.isEmpty {
          #if canImport(UIKit)
            visible = Self.part(of: visible, betweenTheEdgesOf: convert(window.bounds, from: window))
          #else
            if let windowContent = window.contentView {
              visible = Self.part(of: visible, betweenTheEdgesOf: convert(windowContent.bounds, from: windowContent))
            }
          #endif
        }
        rows.showsPart(visible.isNull || visible.height <= 0 ? nil : visible.minY...visible.maxY)
      }

      private static func part(of area: CGRect, betweenTheEdgesOf other: CGRect) -> CGRect {
        let top = max(area.minY, other.minY), bottom = min(area.maxY, other.maxY)
        return bottom > top ? CGRect(x: area.minX, y: top, width: area.width, height: bottom - top) : .null
      }

      /// Updates on the next turn, as SwiftUI may be updating its views now.
      func updateSoon() {
        guard !isUpdateAhead else { return }
        isUpdateAhead = true
        Task { @MainActor [weak self] in
          self?.isUpdateAhead = false
          self?.update()
        }
      }

      #if canImport(UIKit)
        private typealias TableScrollArea = UIScrollView

        override func didMoveToWindow() {
          super.didMoveToWindow()
          scrollObservations = []
          guard window != nil else { return }
          for case let scrollView as UIScrollView in superviews {
            scrollObservations.append(
              scrollView.observe(\.contentOffset) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.update() }
              }
            )
          }
          updateSoon()
        }

        override func layoutSubviews() {
          super.layoutSubviews()
          updateSoon()
        }
      #else
        private typealias TableScrollArea = NSClipView

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
          super.viewDidMoveToWindow()
          let center = NotificationCenter.default
          center.removeObserver(self)
          guard window != nil else { return }
          for case let clipView as NSClipView in superviews {
            clipView.postsBoundsChangedNotifications = true
            clipView.postsFrameChangedNotifications = true
            center.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clipView)
            center.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: clipView)
          }
          updateSoon()
        }

        @objc private func scrolled() { update() }
        @objc private func resized() { updateSoon() }

        override func setFrameSize(_ newSize: NSSize) {
          let isNewHeight = newSize.height != frame.height
          super.setFrameSize(newSize)
          if isNewHeight { updateSoon() }
        }
      #endif
    }

    /// Follows which part of the table behind it shows.
    struct TableVisibleAreaReader {
      let rows: TableRows

      @MainActor private func makeView() -> TableVisibleAreaView {
        let view = TableVisibleAreaView(rows: rows)
        rows.visibleArea = view
        return view
      }
    }
  }

  #if canImport(UIKit)
    extension StructuredText.TableVisibleAreaReader: UIViewRepresentable {
      func makeUIView(context: Context) -> StructuredText.TableVisibleAreaView { makeView() }
      func updateUIView(_ view: StructuredText.TableVisibleAreaView, context: Context) {}
    }
  #else
    extension StructuredText.TableVisibleAreaReader: NSViewRepresentable {
      func makeNSView(context: Context) -> StructuredText.TableVisibleAreaView { makeView() }
      func updateNSView(_ view: StructuredText.TableVisibleAreaView, context: Context) {}
    }
  #endif
#endif
