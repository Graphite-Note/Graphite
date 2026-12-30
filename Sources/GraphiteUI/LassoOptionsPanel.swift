/**
 * File: LassoOptionsPanel.swift
 * -----------------------------
 * Layer: UI
 * Description: The Lasso panel the Pencil bar opens with a second tap on the lasso in use: the lasso's type and
 *              the kinds it takes.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import SwiftUI

#if canImport(UIKit)
/// The Lasso panel (Docs/Lasso-todo.md section 2): Rectangle and Freehand as two large
/// choices, and the "Included in Selection" switches (`LassoSelectionKinds`). Text Boxes is
/// shown only where text boxes go, on PDF pages. Both are kept for every canvas.
struct LassoOptionsPanel: View {
    var offersTextBoxes = false
    @AppStorage(LassoShape.preferenceKey) private var lassoShape = LassoShape.freehand
    @AppStorage(LassoSelectionKinds.preferenceKey) private var storedKinds = LassoSelectionKinds.all.rawValue

    /// The switches shown: Text Boxes only where there are text boxes.
    static func shownKinds(offersTextBoxes: Bool) -> [LassoSelectionKinds.Kind] {
        LassoSelectionKinds.Kind.allCases.filter { kind in kind != .textBoxes || offersTextBoxes }
    }

    private static let shapes: [LassoShape] = [.rectangle, .freehand]
    private static let shapeSpacing: CGFloat = 8

    private var kinds: LassoSelectionKinds {
        let kinds = LassoSelectionKinds(rawValue: storedKinds).intersection(.all)
        return kinds.isEmpty ? .all : kinds
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lasso Type").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: Self.shapeSpacing) {
                ForEach(Self.shapes) { shape in shapeButton(shape) }
            }
            // One darker backing behind the two, which glides to the type chosen.
            .background {
                GeometryReader { geometry in
                    let tileWidth = (geometry.size.width - Self.shapeSpacing) / CGFloat(Self.shapes.count)
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.primary.opacity(0.1))
                        .frame(width: tileWidth)
                        .offset(x: CGFloat(Self.shapes.firstIndex(of: lassoShape) ?? 0) * (tileWidth + Self.shapeSpacing))
                }
            }
            .animation(GraphiteMotion.animation(for: .control), value: lassoShape)
            Text("Included in Selection").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                let shown = Self.shownKinds(offersTextBoxes: offersTextBoxes)
                ForEach(shown) { kind in
                    kindToggle(kind, shownKinds: shown)
                    if kind != shown.last { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(16)
        .frame(width: 300)
    }

    private func shapeButton(_ shape: LassoShape) -> some View {
        let isChosen = lassoShape == shape
        return Button {
            lassoShape = shape
        } label: {
            VStack(spacing: 6) {
                Image(systemName: shape.symbolName).font(.title2)
                Text(shape.title).font(.callout)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .pointerHoverHighlight(in: RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel(shape.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func kindToggle(_ kind: LassoSelectionKinds.Kind, shownKinds: [LassoSelectionKinds.Kind]) -> some View {
        let kinds = kinds.effective(among: shownKinds)
        return Toggle(isOn: Binding(get: { kinds.includes(kind) },
                                    set: { included in storedKinds = kinds.setting(kind, included: included, shownKinds: shownKinds).rawValue })) {
            Label(kind.title, systemImage: kind.symbolName)
        }
        // The last kind on stays on: the lasso always takes something.
        .disabled(kinds.includes(kind) && !kinds.canExclude(kind, shownKinds: shownKinds))
        .padding(.vertical, 8)
    }
}
#endif
