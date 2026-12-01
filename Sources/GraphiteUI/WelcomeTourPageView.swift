/**
 * File: WelcomeTourPageView.swift
 * -------------------------------
 * Layer: UI
 * Description: One page of the welcome tour: its words, its screenshots, and on the last page the buttons to go on.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 17/11/2026
 */

import SwiftUI
import GraphiteCore

/// One page of the welcome tour. In a wide window the words sit beside the screenshot; in a
/// narrow one (an iPhone, an iPad in a split) they stack above it. Either way the page
/// scrolls when Dynamic Type makes it taller than the window.
struct WelcomeTourPageView: View {
    let content: WelcomeTourPageContent
    /// Set on the last page: its buttons to try the Guide vault and open the Guide, and how the vault's button
    /// closes the tour once the vault opens.
    var closeTourForVault: (() -> Void)?
    /// The size of the page's window, which picks the layout and centers a short page.
    @State private var viewportSize = CGSize.zero

    private var isWide: Bool { viewportSize.width >= Self.sideBySideMinimumWidth }

    /// Wide enough for a column of words and a screenshot side by side.
    private static let sideBySideMinimumWidth: CGFloat = 820

    var body: some View {
        ScrollView(.vertical) {
            Group {
                if let phonePage = content.phonePage {
                    phoneLayout(phonePage)
                } else if isWide && !content.screenshots.isEmpty {
                    HStack(alignment: .center, spacing: 40) {
                        words.frame(maxWidth: 400)
                        WelcomeTourScreenshots(screenshots: content.screenshots)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 28) {
                        heading
                        if !content.screenshots.isEmpty { WelcomeTourScreenshots(screenshots: content.screenshots) }
                        points
                        tryButtons
                    }
                    .frame(maxWidth: content.pointLayout.maximumStackedWidth)
                }
            }
            .padding(.horizontal, isWide ? 48 : 24)
            // Clear of Skip, at the top of the screen.
            .padding(.top, content.phonePage == nil ? 52 : 60)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, minHeight: viewportSize.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGSize.self) { geometry in geometry.size } action: { size in
            viewportSize = size
        }
    }

    /// An iPhone page: its picture, a shorter heading and the points, which fit one screen of a current iPhone at the
    /// standard text size and scroll at larger ones.
    private func phoneLayout(_ phonePage: WelcomeTourPhonePage) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if let picture = phonePage.picture { WelcomeTourPhonePictureView(picture: picture) } else { headingSymbol }
            VStack(alignment: .leading, spacing: 8) {
                Text(content.title)
                    .font(.title.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(content.summary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(content.points) { point in WelcomeTourPointRow(point: point) }
            }
            tryButtons
        }
        .frame(maxWidth: content.pointLayout.maximumStackedWidth, alignment: .leading)
    }

    private var headingSymbol: some View {
        Image(systemName: content.systemImage)
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(.tint)
            .frame(width: 52, height: 52)
            .background(.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 24) {
            heading
            points
            tryButtons
        }
    }

    @ViewBuilder private var tryButtons: some View {
        if let closeTourForVault { WelcomeTourTryButtons(closeTour: closeTourForVault) }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 14) {
            headingSymbol
            Text(content.title)
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(content.summary)
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var points: some View {
        switch content.pointLayout {
        case .list:
            VStack(alignment: .leading, spacing: 18) {
                ForEach(content.points) { point in WelcomeTourPointRow(point: point) }
            }
        case .tiles:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(content.points) { point in
                    WelcomeTourPointRow(point: point)
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }
}

/// One point of a page: an icon, a title (or Markdown to type) and where to find it.
private struct WelcomeTourPointRow: View {
    let point: WelcomeTourPoint

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: point.systemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                title
                Text(point.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let destination = point.destination {
                    Link(destination: destination) {
                        Label((destination.host() ?? "") + destination.path(), systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.medium))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var title: some View {
        switch point.title {
        case .words(let words):
            Text(words).font(.headline)
        case .syntax(let markdown):
            Text(verbatim: markdown)
                .font(.callout.monospaced().weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

/// The page's screenshots. With several, a segmented control above them picks which one
/// shows, in the light or the dark appearance.
private struct WelcomeTourScreenshots: View {
    let screenshots: [WelcomeTourScreenshot]
    @State private var shownScreenshotName: String?

    private var shownScreenshot: WelcomeTourScreenshot? {
        screenshots.first { screenshot in screenshot.assetName == shownScreenshotName } ?? screenshots.first
    }

    var body: some View {
        VStack(spacing: 14) {
            if screenshots.count > 1 {
                Picker("Screenshot", selection: Binding(get: { shownScreenshot?.assetName ?? "" }, set: { name in shownScreenshotName = name })) {
                    ForEach(screenshots) { screenshot in Text(screenshot.label).tag(screenshot.assetName) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if let shownScreenshot {
                WelcomeTourPicture(screenshot: shownScreenshot)
                    .id(shownScreenshot.assetName)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(GraphiteMotion.animation(for: .surface), value: shownScreenshot?.assetName)
    }
}

/// One screenshot, from the welcome tour's add-on pack, which comes with the app or is downloaded.
/// Until it is read a placeholder of the same shape says the pictures are on their way, or why they are not.
private struct WelcomeTourPicture: View {
    let screenshot: WelcomeTourScreenshot
    @Environment(AddOnLibrary.self) private var addOns: AddOnLibrary?
    @Environment(\.colorScheme) private var colorScheme

    /// Most tour screenshots are a window's shape; the placeholder takes it until one arrives.
    private static let placeholderAspectRatio: CGFloat = 1.48

    private var pack: AddOnPack? { WelcomeTourScreenshotPack.forThisPlatform }

    private var location: URL? {
        guard let pack else { return nil }
        let name = WelcomeTourScreenshotPack.fileName(of: screenshot.assetName, isDark: colorScheme == .dark)
        return addOns?.location(ofFileNamed: name, in: pack)
    }

    var body: some View {
        AsyncImage(url: location) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(screenshot.accessibilityDescription)
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(.fill.tertiary)
            VStack(spacing: 12) {
                switch pack.map({ pack in addOns?.state(of: pack) ?? .notDownloaded }) ?? .notDownloaded {
                case .failed(let reason):
                    Image(systemName: "photo").font(.title).foregroundStyle(.secondary)
                    Text("The pictures could not be downloaded. \(reason.explanation)")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let pack, let addOns { Button("Try Again") { addOns.download(pack) }.buttonStyle(.bordered) }
                case .notDownloaded, .downloading:
                    ProgressView()
                    Text("Downloading the pictures…").font(.callout).foregroundStyle(.secondary)
                case .checking, .downloaded:
                    // On the device already: the picture is read in a moment, and nothing is downloaded.
                    ProgressView()
                }
            }
            .padding(24)
        }
        .aspectRatio(Self.placeholderAspectRatio, contentMode: .fit)
    }
}
