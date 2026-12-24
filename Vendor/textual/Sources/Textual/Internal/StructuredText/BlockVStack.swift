import SwiftUI

// MARK: - Overview
//
// BlockVStack arranges blocks vertically with CSS-style margin collapsing behavior. Adjacent
// blocks' top and bottom spacing collapses by taking the maximum value rather than summing,
// matching how CSS margins work.
//
// List items can override block spacing with environment-driven list item spacing for consistent
// spacing within lists regardless of individual block preferences.
//
// Graphite patch 65: a list inside others keeps a width its text can be read in. Once its indentation
// leaves less, it is laid out that wide and reaches back over the indentation of the lists around it, up
// to the edge its text ends at. Upstream set such lists in letter by letter, and one with no width left
// took no room at all, which put the lists around it out of place.

extension StructuredText {
  struct BlockVStack<Content: View>: View {
    @Environment(\.multilineTextAlignment) private var textAlignment

    private let content: Content
    /// Graphite patch 65: the width the blocks are laid out in where they are offered less.
    private let minimumWidth: CGFloat

    init(minimumWidth: CGFloat = 0, @ViewBuilder content: () -> Content) {
      self.minimumWidth = minimumWidth
      self.content = content()
    }

    var body: some View {
      Group(subviews: content) { children in
        BlockVStackLayout(textAlignment: textAlignment, minimumWidth: minimumWidth) {
          ForEach(children) { child in
            BlockLayoutView(child, requestedBlockSpacing: StructuredText.blockSpacing(of: child))
          }
        }
        // Graphite patch: the stack's spacing, as the block preference gives it, for a stack
        // around this one (patch 36).
        .containerValue(\.textualContainedBlockSpacing, StructuredText.blockSpacing(of: children))
      }
    }
  }
}

extension AttributedSubstring {
  /// Graphite patch 65: the least width the list `intent`, whose text this is, is laid out in, about a word or two of
  /// text: 0 for a list that is not inside an item of another.
  func minimumWidth(ofList intent: PresentationIntent.IntentType?, in environment: TextEnvironmentValues) -> CGFloat {
    // The components go from the innermost to the outermost.
    guard let intent, let components = runs.first?.presentationIntent?.components,
      let index = components.firstIndex(where: { component in component.identity == intent.identity }),
      components[(index + 1)...].contains(where: { component in if case .listItem = component.kind { true } else { false } })
    else { return 0 }
    return FontScaled<CGFloat>.fontScaled(8).resolve(in: environment)
  }
}

extension StructuredText {
  struct BlockAlignmentKey: LayoutValueKey {
    static let defaultValue: TextAlignment? = nil
  }

  fileprivate struct BlockLayoutView<Content: View>: View {
    @Environment(\.listItemSpacingEnabled) private var listItemSpacingEnabled
    @Environment(\.resolvedListItemSpacing) private var resolvedListItemSpacing

    /// The spacing the preference gave, kept only when it is not the requested one.
    @State private var preferredBlockSpacing: BlockSpacing?

    private let content: Content
    private let requestedBlockSpacing: BlockSpacing

    init(_ content: Content, requestedBlockSpacing: BlockSpacing) {
      self.content = content
      self.requestedBlockSpacing = requestedBlockSpacing
    }

    var body: some View {
      // Graphite patch: a list's items are spaced by the list item spacing alone, which the
      // environment already holds; read from the preference, as upstream did, it reached the
      // layout only in a second pass, after the first had spaced the items by their views.
      if listItemSpacingEnabled {
        content
          .layoutValue(key: BlockSpacingKey.self, value: resolvedListItemSpacing)
      } else {
        // Graphite patch: the block is spaced at once by the spacing it requests, which its
        // container values hold in the update that makes it (patch 36). Upstream spaced it by
        // the preference alone, which reached the layout only in a second pass, after the
        // first had spaced the blocks by their views. The preference is still read: a style
        // that requests its spacing inside a view of its own, out of the container values'
        // reach, is spaced by it in a second pass, as upstream.
        let blockSpacing = preferredBlockSpacing ?? requestedBlockSpacing
        content
          .onPreferenceChange(BlockSpacingKey.self) { @MainActor value in
            if value != blockSpacing { preferredBlockSpacing = value }
          }
          .layoutValue(key: BlockSpacingKey.self, value: blockSpacing)
      }
    }
  }

  fileprivate struct BlockVStackLayout: Layout {
    struct Cache {
      let spacings: [CGFloat]
    }

    let textAlignment: TextAlignment
    let minimumWidth: CGFloat

    /// The width the blocks are laid out in when offered `width`.
    private func contentWidth(offered width: CGFloat?) -> CGFloat? {
      width.map { width in max(width, minimumWidth) }
    }

    func makeCache(subviews: Subviews) -> Cache {
      return Cache(
        spacings: subviews.indices.dropLast().map { index in
          let current = subviews[index]
          let next = subviews[index + 1]
          let currentBottom = current[BlockSpacingKey.self].bottom
          let nextTop = next[BlockSpacingKey.self].top

          // Take the maximum block spacing, otherwise the preferred view spacing
          return [currentBottom, nextTop].compactMap(\.self).max()
            ?? current.spacing.distance(to: next.spacing, along: .vertical)
        }
      )
    }

    func sizeThatFits(
      proposal: ProposedViewSize,
      subviews: Subviews, cache: inout Cache
    ) -> CGSize {
      if let width = proposal.width, width <= 0 {
        return .zero
      }

      var size = CGSize.zero
      let contentWidth = contentWidth(offered: proposal.width)

      for view in subviews {
        let viewSize = view.sizeThatFits(.init(width: contentWidth, height: nil))
        size.height += viewSize.height
        size.width = max(size.width, viewSize.width)
      }

      size.height += cache.spacings.reduce(0, +)
      if let width = proposal.width, width < minimumWidth { size.width = width }

      return size
    }

    func placeSubviews(
      in bounds: CGRect,
      proposal: ProposedViewSize,
      subviews: Subviews, cache: inout Cache
    ) {
      var currentY: CGFloat = 0
      let contentWidth = contentWidth(offered: proposal.width)
      // Nothing to reach back over in a view that asks how wide the text can get: its infinite offer less itself is no number.
      let reachBack = proposal.width.map { width in width < minimumWidth ? minimumWidth - width : 0 } ?? 0

      for (index, view) in zip(subviews.indices, subviews) {
        let viewProposal = ProposedViewSize(width: contentWidth, height: nil)
        let viewSize = view.sizeThatFits(viewProposal)

        var point = bounds.origin
        let alignment = view[BlockAlignmentKey.self] ?? textAlignment

        switch alignment {
        case .leading:
          point.x -= reachBack
        case .center:
          point.x += (bounds.width - viewSize.width) / 2
        case .trailing:
          point.x += bounds.width - viewSize.width
        }

        point.y += currentY

        view.place(at: point, proposal: viewProposal)

        currentY += viewSize.height

        if index < subviews.count - 1 {
          currentY += cache.spacings[index]
        }
      }
    }
  }
}

@available(tvOS, unavailable)
@available(watchOS, unavailable)
#Preview {
  @Previewable @State var textAlignment = TextAlignment.leading
  @Previewable @State var blockSpacing: CGFloat = 1

  VStack {
    GroupBox {
      Picker("Text Alignment", selection: $textAlignment) {
        Text("Leading").tag(TextAlignment.leading)
        Text("Center").tag(TextAlignment.center)
        Text("Trailing").tag(TextAlignment.trailing)
      }
      .pickerStyle(.segmented)
      HStack {
        Text("2nd / 3rd Spacing")
        Slider(value: $blockSpacing, in: 0...3)
      }
    }
    Spacer()
    StructuredText.BlockVStack {
      Text(
        """
        Listen to your sister, Morty. To live is to risk it all, otherwise you’re just an inert \
        chunk of randomly assembled molecules drifting wherever the universe blows you.
        """
      )
      .textual.blockSpacing(.fontScaled(bottom: 1))
      Text(
        """
        Listen, Morty, I hate to break it to you but what people call "love" is just a chemical \
        reaction that compels animals to breed. It hits hard, Morty, then it slowly fades, \
        leaving you stranded in a failing marriage. I did it. Your parents are gonna do it. \
        Break the cycle, Morty. Rise above. Focus on science.
        """
      )
      .textual.blockSpacing(.fontScaled(bottom: blockSpacing))
      Text(
        """
        Wow, I really Cronenberged up the whole place, huh Morty? Just a bunch a Cronenbergs \
        walkin' around.
        """
      )
      .textual.blockSpacing(.fontScaled(top: 1, bottom: 1))
    }
    .border(Color.red)
    Spacer()
  }
  .multilineTextAlignment(textAlignment)
  .padding()
}
