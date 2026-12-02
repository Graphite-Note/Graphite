/**
 * File: ArrangementBar.swift
 * --------------------------
 * Layer: UI
 * Description: The bar under a drawing or a PDF page while a picture or a text box is arranged: a line saying what
 *              the finger can do, and the buttons for what it cannot, with Done. On one row where they fit; on a
 *              phone's width the line has a row of its own above the buttons, so neither is cut off.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import SwiftUI

struct ArrangementBar<Controls: View>: View {
    let hint: String
    @ViewBuilder let controls: Controls

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                Text(hint).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 8)
                controls
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(hint).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    controls
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        // On a phone a bar, kept to the largest standard text size as the bottom bar is: at the accessibility sizes the hint
        // alone took five lines over the drawing (checked in ArrangementBarPhoneHostedTests' picture, 2026-12-02).
        .dynamicTypeSize(SettingsDevice.current == .phone ? ...DynamicTypeSize.xxxLarge : ...DynamicTypeSize.accessibility5)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
#endif
