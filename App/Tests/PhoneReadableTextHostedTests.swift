/**
 * File: PhoneReadableTextHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: On an iPhone, explanatory text reads at WCAG's 4.5:1 in light and dark, measured from rendered pixels as
 *              well as from the colour, and the Daily Notes calendar keeps its month's name on one line above its
 *              buttons, with a usable day grid, at the largest text size.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The accessibility check of 2026-12-04 measured the system's secondary grey from the simulator's pixels at 3.4:1 on
/// white and 3.3:1 on Settings' grouped background, under the 4.5:1 WCAG asks of text, and the calendar's month broke
/// mid-word at the accessibility text sizes. Nothing here plays sound.
@MainActor
final class PhoneReadableTextHostedTests: SettingsHostedTestCase {
    /// The contrast WCAG asks of text of an ordinary size.
    private let minimumTextContrast = AccentLegibility.minimumTextContrast

    private func traits(_ style: UIUserInterfaceStyle, _ contrast: UIAccessibilityContrast) -> UITraitCollection {
        UITraitCollection { traits in
            traits.userInterfaceStyle = style
            traits.accessibilityContrast = contrast
        }
    }

    private func luminance(of color: UIColor, with traits: UITraitCollection) throws -> Double {
        let components = try XCTUnwrap(color.resolvedColor(with: traits).sRGBComponents)
        return AccentLegibility.relativeLuminance(red: components.red, green: components.green, blue: components.blue)
    }

    // MARK: The colour

    func testTheExplanatoryGreyReadsOnEverySurfaceTextSitsOnInEveryAppearance() throws {
        let surfaces: [(name: String, color: UIColor)] = [
            ("background", .systemBackground), ("grouped background", .systemGroupedBackground),
            ("grouped cell", .secondarySystemGroupedBackground), ("secondary background", .secondarySystemBackground),
            ("elevated cell", .tertiarySystemGroupedBackground),
        ]
        for style in [UIUserInterfaceStyle.light, .dark] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                let appearance = traits(style, contrast)
                let grey = try luminance(of: PlatformColor.explanatoryText, with: appearance)
                for surface in surfaces {
                    let ratio = AccentLegibility.contrast(betweenLuminance: grey, and: try luminance(of: surface.color, with: appearance))
                    XCTAssertGreaterThanOrEqual(ratio, minimumTextContrast, "\(style.rawValue) \(contrast.rawValue) on the \(surface.name)")
                }
                let onBackground = AccentLegibility.contrast(betweenLuminance: grey, and: try luminance(of: .systemBackground, with: appearance))
                if contrast == .high {
                    XCTAssertGreaterThanOrEqual(onBackground, AccentLegibility.increasedTextContrast, "Increase Contrast, \(style.rawValue)")
                }
            }
        }
    }

    // MARK: Rendered pixels

    /// The contrast of what is drawn in `frame` (in the window's points): the most common colour is the background, and
    /// the text is the pixel farthest from it after the last half percent, which edges of other drawings can reach.
    private func renderedContrast(of frame: CGRect, in window: UIWindow) throws -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let image = try XCTUnwrap(picture.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let crop = frame.applying(CGAffineTransform(scaleX: 3, y: 3)).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        XCTAssertFalse(crop.isEmpty, "The element is on the screen: \(frame)")
        var counts: [Int: Int] = [:]
        var luminances: [Double] = []
        for row in Int(crop.minY)..<Int(crop.maxY) {
            for column in Int(crop.minX)..<Int(crop.maxX) {
                let offset = (row * width + column) * 4
                let red = pixels[offset], green = pixels[offset + 1], blue = pixels[offset + 2]
                counts[Int(red) << 16 | Int(green) << 8 | Int(blue), default: 0] += 1
                luminances.append(AccentLegibility.relativeLuminance(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255))
            }
        }
        let backgroundKey = try XCTUnwrap(counts.max { first, second in first.value < second.value }?.key)
        let background = AccentLegibility.relativeLuminance(red: Double(backgroundKey >> 16 & 255) / 255, green: Double(backgroundKey >> 8 & 255) / 255,
                                                            blue: Double(backgroundKey & 255) / 255)
        let ratios = luminances.map { pixel in AccentLegibility.contrast(betweenLuminance: pixel, and: background) }.sorted()
        return ratios[min(ratios.count - 1, Int(Double(ratios.count) * 0.995))]
    }

    private func hostInAppearance(_ view: some View, _ style: UIUserInterfaceStyle, size: CGSize = CGSize(width: 402, height: 874))
        throws -> UIHostingController<AnyView> {
        let controller = try host(view, size: size, horizontalSizeClass: .compact)
        window?.overrideUserInterfaceStyle = style
        return controller
    }

    func testTheWelcomeToursExplanationReadsInLightAndDark() async throws {
        let page = try XCTUnwrap(WelcomeTourPage.pages(for: .phone).first)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let controller = try hostInAppearance(ScrollView {
                WelcomeTourPhonePageLayout(content: page.content, picture: nil).padding(.horizontal, WelcomeTourPhonePageLayout.sideMargin)
            }.background(Color(uiColor: .systemBackground)), style)
            let summary = try await element(in: controller, "the page's explanation") { object in object.accessibilityLabel == page.content.summary }
            let window = try XCTUnwrap(window)
            XCTAssertGreaterThanOrEqual(try renderedContrast(of: summary.accessibilityFrame, in: window), minimumTextContrast, "\(style.rawValue)")
        }
    }

    func testAnotherMonthsDaysInTheCalendarReadInLightAndDark() async throws {
        let calendar = Calendar.autoupdatingCurrent
        let today = CalendarDay(year: 2026, month: 12, day: 4)
        let month = CalendarMonth(containing: today)
        let otherMonthDay = try XCTUnwrap(month.weeks(in: calendar).flatMap { week in week }.first { day in !month.contains(day) },
                                          "December 2026 starts on a Tuesday, after a day of November.")
        let label = try XCTUnwrap(otherMonthDay.startDate(in: calendar)).formatted(.dateTime.weekday(.wide).day().month(.wide))
        for style in [UIUserInterfaceStyle.light, .dark] {
            let controller = try hostInAppearance(CalendarMonthGrid(month: month, calendar: calendar, today: today, selectedDay: today,
                                                                    daysWithNotes: [], accent: .blue) { _ in }
                .padding(.horizontal, 20).frame(maxHeight: .infinity, alignment: .top).background(Color(uiColor: .systemBackground)), style)
            let day = try await element(in: controller, "a day of November") { object in object.accessibilityLabel == label }
            let window = try XCTUnwrap(window)
            XCTAssertGreaterThanOrEqual(try renderedContrast(of: day.accessibilityFrame, in: window), minimumTextContrast, "\(style.rawValue)")
        }
    }

    // MARK: The calendar at the largest text size

    func testTheCalendarsMonthStaysOnOneLineAboveItsButtonsAndTheDaysStayUsableAtTheLargestTextSize() async throws {
        let vault = try TemporaryVault.make(prefix: "PhoneCalendarLargestText", files: ["Note.md": "# One\n"], for: self).root
        device.defaults.set(SidebarPanel.calendar.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 402, height: 874), horizontalSizeClass: .compact)
        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        let largest = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let calendar = Calendar.autoupdatingCurrent
        let monthTitle = CalendarMonth(containing: CalendarDay(.now, in: calendar)).title(in: calendar)

        let title = try await element(in: controller, "the month's name") { object in object.accessibilityLabel == monthTitle }
        let previous = try await element(in: controller, "Previous Month") { object in object.accessibilityLabel == "Previous Month" }
        let headlineLine = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: largest).lineHeight
        XCTAssertLessThan(title.accessibilityFrame.height, headlineLine * 1.5, "\(monthTitle) is on one line: \(title.accessibilityFrame)")
        XCTAssertLessThanOrEqual(title.accessibilityFrame.maxY, previous.accessibilityFrame.minY + 1, "The name is above the buttons.")
        XCTAssertLessThanOrEqual(title.accessibilityFrame.maxX, 402, "The name stays on the screen.")

        let bodyLine = UIFont.preferredFont(forTextStyle: .body, compatibleWith: largest).lineHeight
        for name in ["Today", "Capture"] {
            let button = try await element(in: controller, name) { object in object.accessibilityLabel == name }
            XCTAssertLessThan(button.accessibilityFrame.height, bodyLine * 1.5, "\(name) is on one line: \(button.accessibilityFrame)")
            XCTAssertLessThanOrEqual(button.accessibilityFrame.maxX, 402, "\(name) stays on the screen.")
        }

        // A day's button reads its weekday, its number and its month ("Tuesday, 1 December").
        let monthNames = calendar.monthSymbols
        let dayButtons = accessibilityElements(in: controller.view).filter { object in
            let label = object.accessibilityLabel ?? ""
            return object.accessibilityTraits.contains(.button) && monthNames.contains { month in label.hasSuffix(month) || label.contains(month + ",") }
        }
        // iPhone Duo's closed display takes a column of the width for the bars at its side.
        let contentWidth = 402 - controller.view.safeAreaInsets.left - controller.view.safeAreaInsets.right
        XCTAssertGreaterThanOrEqual(dayButtons.count, 28, "Every day of the month is a button: \(dayButtons.count)")
        for day in dayButtons {
            XCTAssertGreaterThanOrEqual(day.accessibilityFrame.height, CalendarMonthGrid.touchTargetSide - 0.1, "\(day.accessibilityLabel ?? "") takes a finger")
            XCTAssertLessThanOrEqual(day.accessibilityFrame.maxX, 402.5, "\(day.accessibilityLabel ?? "") stays on the screen")
            XCTAssertGreaterThanOrEqual(day.accessibilityFrame.width, contentWidth / 7 - 12, "\(day.accessibilityLabel ?? "") keeps its column")
        }
    }

    func testTheMonthHeaderStacksOnlyAtTheAccessibilitySizes() {
        XCTAssertFalse(CalendarMonthHeaderLayout.stacksTitleAboveButtons(at: .large))
        XCTAssertFalse(CalendarMonthHeaderLayout.stacksTitleAboveButtons(at: .xxxLarge))
        XCTAssertTrue(CalendarMonthHeaderLayout.stacksTitleAboveButtons(at: .accessibility1))
        XCTAssertTrue(CalendarMonthHeaderLayout.stacksTitleAboveButtons(at: .accessibility5))
    }
}
#endif
