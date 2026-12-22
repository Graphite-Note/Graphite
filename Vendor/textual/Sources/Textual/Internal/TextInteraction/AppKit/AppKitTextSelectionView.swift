#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
  import SwiftUI

  // MARK: - Overview
  //
  // `AppKitTextSelectionView` renders selection highlights for a single `Text.Layout`.
  //
  // Each text fragment provides its own resolved layout and origin. The view reads the shared
  // `TextSelectionModel` from the environment, computes selection rectangles for the current
  // range within this layout, and paints them in a `Canvas` behind the text.
  //
  // Graphite patch 49: while every text of a group is selected, the whole of each layout is painted, also of a text that
  // cannot be selected by itself and has no model.

  struct AppKitTextSelectionView: View {
    @Environment(TextSelectionModel.self) private var textSelectionModel: TextSelectionModel?
    @Environment(TextSelectionCoordinator.self) private var coordinator: TextSelectionCoordinator?
    @State private var selectionRects: [TextSelectionRect] = []

    private let layout: Text.Layout
    private let origin: CGPoint

    init(layout: Text.Layout, origin: CGPoint) {
      self.layout = layout
      self.origin = origin
    }

    var body: some View {
      Group {
        if selectionRects.isEmpty {
          Color.clear
        } else {
          Canvas { context, _ in
            context.translateBy(x: origin.x, y: origin.y)
            for selectionRect in selectionRects {
              context.fill(
                Path(selectionRect.rect.integral),
                with: .color(.init(nsColor: .selectedTextBackgroundColor))
              )
            }
          }
        }
      }
      .onChange(of: textSelectionModel?.selectedRange, initial: true, updateSelectionRects)
      .onChange(of: coordinator?.selectsAllTexts, updateSelectionRects)
      .onChange(of: layout, initial: true, updateSelectionRects)
    }

    private func updateSelectionRects() {
      if coordinator?.selectsAllTexts == true {
        selectionRects = Self.rects(ofWholeLinesIn: layout)
      } else if let textSelectionModel,
        let selectedRange = textSelectionModel.selectedRange
      {
        selectionRects = textSelectionModel.selectionRects(for: selectedRange, layout: layout)
      } else {
        selectionRects = []
      }
    }

    /// Each line, reaching up to the one before it as a selection over both does.
    private static func rects(ofWholeLinesIn layout: Text.Layout) -> [TextSelectionRect] {
      var previousMaxY: CGFloat?
      return layout.map { line in
        var rect = line.typographicBounds.rect
        if let previousMaxY, rect.minY > previousMaxY {
          rect.size.height += rect.minY - previousMaxY
          rect.origin.y = previousMaxY
        }
        previousMaxY = rect.maxY
        return TextSelectionRect(rect: rect, layoutDirection: .leftToRight)
      }
    }
  }
#endif
