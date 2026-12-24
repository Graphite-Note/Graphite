/**
 * File: BlockDirection.swift
 * --------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 64: the side each block of a text starts from, which its first letter decides.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI

// MARK: - Overview
//
// A Web page gives a block the direction of the first letter in it (`dir="auto"`), and the block, its
// marker, its bar and its indentation then stand on that side. Here a block of its own direction is
// laid out in the environment of that direction, across the whole width, so that everything in it that
// is leading or trailing follows.
//
// A paragraph, a heading, a list item, a quote, a table and a cell of a table each take their own; one
// without a letter keeps that of the block around it. Code and formulas always run from left to right.
//
// Nothing is looked at in a text without a letter that runs from right to left, inside blocks that run
// from left to right: its blocks are given no direction (`BlockContent.containerDirection` is nil).

extension StructuredText.BlockContent {
  /// The direction of `run`, a block inside one that runs in `containerDirection`; nil where none is decided.
  func direction(of run: AttributedString.BlockRuns.BlockRun) -> LayoutDirection? {
    guard let containerDirection else { return nil }
    let block = content[run.range]
    switch run.intent?.kind {
    case .codeBlock: return .leftToRight
    case .orderedList, .unorderedList, .thematicBreak: return containerDirection
    case .paragraph where block.isMathBlock: return .leftToRight
    default: return block.directionOfFirstLetter ?? containerDirection
    }
  }
}

extension AttributedString.BlockRuns.BlockRun {
  /// Whether the block stays as wide as it is in a direction of its own: a formula on a line of its own, which the
  /// blocks' stack centers, and code, which its style lays out.
  func keepsItsWidth(in content: some AttributedStringProtocol) -> Bool {
    switch intent?.kind {
    case .codeBlock: true
    case .paragraph: content[range].isMathBlock
    default: false
    }
  }
}

extension AttributedStringProtocol {
  /// The direction of the text's first letter; nil without one. Signs, digits, emoji and what stands for a
  /// picture, a formula or a checkbox have none.
  var directionOfFirstLetter: LayoutDirection? {
    for run in runs where run.textual.attachment == nil && run.imageURL == nil {
      if let direction = self[run.range].unicodeScalars.lazy.compactMap(\.directionOfLetter).first { return direction }
    }
    return nil
  }
}

extension AttributedString {
  /// The text with each of its lines on the side of the line's own first letter, for a paragraph that runs in
  /// `direction`: a verse and its translation in one paragraph stand on two sides. As it is where every line
  /// runs as the paragraph does.
  func linesOnTheirOwnSides(in direction: LayoutDirection) -> AttributedString {
    var text = self
    guard #available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *) else { return text }
    let lines = text.linesWithDirections(in: direction)
    guard lines.contains(where: { line in line.direction != direction }) else { return text }
    for line in lines {
      text[line.range].writingDirection = line.direction == .rightToLeft ? .rightToLeft : .leftToRight
      text[line.range].alignment = line.direction == .rightToLeft ? .right : .left
    }
    return text
  }

  /// The lines that end at a line break, each with its direction: `direction` for one without a letter.
  private func linesWithDirections(
    in direction: LayoutDirection
  ) -> [(range: Range<AttributedString.Index>, direction: LayoutDirection)] {
    var lines: [(range: Range<AttributedString.Index>, direction: LayoutDirection)] = []
    var lineStart = startIndex
    var lineDirection: LayoutDirection?
    var index = startIndex
    while index < endIndex {
      let scalar = unicodeScalars[index]
      index = unicodeScalars.index(after: index)
      if scalar == "\n" || scalar == "\u{2028}" {
        lines.append((lineStart..<index, lineDirection ?? direction))
        (lineStart, lineDirection) = (index, nil)
      } else if lineDirection == nil {
        lineDirection = scalar.directionOfLetter
      }
    }
    if lineStart < endIndex { lines.append((lineStart..<endIndex, lineDirection ?? direction)) }
    return lines
  }
}

extension String {
  /// Whether the text may hold a letter that runs from right to left, told by the first byte of its characters:
  /// quick over a whole note, and never wrong in saying no.
  var mayHoldRightToLeftLetters: Bool {
    utf8.contains { byte in (0xD6...0xE0).contains(byte) || byte == 0xEF || byte == 0xF0 }
  }
}

extension UnicodeScalar {
  /// The blocks of Hebrew, Arabic, Syriac, Thaana, N'Ko and the older scripts written from right to left.
  var isWrittenFromRightToLeft: Bool {
    switch value {
    case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFC, 0x10800...0x10FFF, 0x1E800...0x1EFFF: true
    default: false
    }
  }

  /// The direction a text beginning with this character runs in; nil for a character that is no letter.
  fileprivate var directionOfLetter: LayoutDirection? {
    switch value {
    case 0x41...0x5A, 0x61...0x7A: .leftToRight
    case 0..<0xAA: nil
    default: properties.isAlphabetic ? (isWrittenFromRightToLeft ? .rightToLeft : .leftToRight) : nil
    }
  }
}

extension View {
  /// For what is drawn over or behind a text or a table at the places its layout names. Those are told from the left,
  /// while a block that runs from right to left has its views' offsets counted from the right.
  nonisolated func placedFromTheLeft() -> some View {
    environment(\.layoutDirection, .leftToRight)
  }

  /// Lays a list's number out as the item's text runs: the point after it stands at its left in an item that runs
  /// from right to left. A number alone has no letter to tell it, and its direction would be left to right.
  @ViewBuilder
  func markerDirection(_ direction: LayoutDirection?) -> some View {
    if direction == .rightToLeft, #available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *) {
      writingDirection(strategy: .layoutBased)
    } else {
      self
    }
  }

  /// Lays a block out in its own direction, on the side it starts from, inside a block that runs in
  /// `containerDirection`. A block that runs as the one around it is left as it is.
  @ViewBuilder
  func blockDirection(_ direction: LayoutDirection?, inside containerDirection: LayoutDirection?, fillsWidth: @autoclosure () -> Bool = true) -> some View {
    if let direction, direction != containerDirection {
      if fillsWidth() {
        frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, direction)
      } else {
        environment(\.layoutDirection, direction)
      }
    } else {
      self
    }
  }
}
