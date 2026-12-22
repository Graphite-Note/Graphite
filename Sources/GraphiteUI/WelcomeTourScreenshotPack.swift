/**
 * File: WelcomeTourScreenshotPack.swift
 * -------------------------------------
 * Layer: UI
 * Description: The welcome tour's pictures as a pack: the files each platform takes and the commit they come from.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The welcome tour's screenshots (`AddOnPack`), there when Graphite is first installed and removable in
/// Settings. iPad and iPhone get the iPad pictures (2440 KB) as the On-Demand Resources tag
/// `onDemandResourcesTag`, one of the App Store's initial install tags. macOS has no On-Demand Resources,
/// and a file in the signed app's bundle cannot be removed, so the Mac downloads its own (1966 KB) from the
/// repository at the first launch, while the last vault reopens (`fetchesPicturesAtLaunch`;
/// `Docs/App-size-todo.md`, section 2). Where the tag is not there, as in a build run from Xcode without its
/// host or once iOS took the space back and cannot download it again, iOS downloads the pack the same way.
/// The files are `AddOns/WelcomeTour` of the repository at `revision`, and the iOS project's resources;
/// `scripts/check-add-on-packs.py` checks that this list matches both.
enum WelcomeTourScreenshotPack {
    static let revision = "0c6d6465bf94ac7a88f08337863bd021978e34bf"
    /// The tag of the iPad and iPhone pictures in `Graphite.xcodeproj`, an initial install tag of the app target.
    static let onDemandResourcesTag = "WelcomeTourPictures"
    private static let baseAddress = URL(string: "https://raw.githubusercontent.com/Graphite-Note/Graphite/\(revision)/AddOns/WelcomeTour")

    /// The pack this platform uses, or nil if its address could not be formed.
    static var forThisPlatform: AddOnPack? {
        guard let baseAddress else { return nil }
        #if os(macOS)
        return AddOnPack(id: "welcome-tour-screenshots-mac", title: "Welcome Tour Pictures", revision: revision,
                          baseAddress: baseAddress, files: macFiles, delivery: .downloadOnly)
        #else
        return AddOnPack(id: "welcome-tour-screenshots", title: "Welcome Tour Pictures", revision: revision,
                          baseAddress: baseAddress, files: touchFiles, delivery: .onDemandResourcesTag(onDemandResourcesTag))
        #endif
    }

    /// The file of `assetName` in the light or the dark appearance, as this platform names it.
    static func fileName(of assetName: String, isDark: Bool) -> String {
        #if os(macOS)
        "\(assetName)-mac-\(isDark ? "dark" : "light").jpg"
        #else
        "\(assetName)-\(isDark ? "dark" : "light").jpg"
        #endif
    }

    private static let touchFiles: [AddOnFile] = [
        AddOnFile(name: "WelcomeTourBasesGallery-dark.jpg", byteCount: 138167,
                  sha256: "9ed133ef91530fbd0d46d68a1e570bac2b1a6838b277f41de1d8411c93baf5ef"),
        AddOnFile(name: "WelcomeTourBasesGallery-light.jpg", byteCount: 129599,
                  sha256: "ed37bf436a7b3a4455b1802a10fc6858a3241255c517f56aa9b3433689354e2c"),
        AddOnFile(name: "WelcomeTourCorePlugins-dark.jpg", byteCount: 102108,
                  sha256: "95791375f24bdfa5d0a2ba147bf9605ebef25fb5fe02cb27d301326c9f2e15a9"),
        AddOnFile(name: "WelcomeTourCorePlugins-light.jpg", byteCount: 109678,
                  sha256: "5258aa75cacc02acde162d8bf0fc2443a82feff7821784305ce3eb2ddc651a9b"),
        AddOnFile(name: "WelcomeTourDrawingCanvas-dark.jpg", byteCount: 49635,
                  sha256: "03bbe434a7a8ba2086548fc3cdd3353765926523a6ee70ec7fc071a30fe3c228"),
        AddOnFile(name: "WelcomeTourDrawingCanvas-light.jpg", byteCount: 46719,
                  sha256: "bfc789ef60ce5155be213b6b7f4020c271300fb0625b7be7329b2dcd515dcf07"),
        AddOnFile(name: "WelcomeTourDrawingInNote-dark.jpg", byteCount: 96919,
                  sha256: "6bd2726bdc7e2e0d1901da991908a4960661f0fdf39241718c36a7d4f0687135"),
        AddOnFile(name: "WelcomeTourDrawingInNote-light.jpg", byteCount: 90741,
                  sha256: "3bee9033a3705a12b3053b73b679290274d39ffd5d260b915b114498213ffa32"),
        AddOnFile(name: "WelcomeTourEmbeddedNote-dark.jpg", byteCount: 95898,
                  sha256: "c3afefbb7f50555cd79b92c173ba0e43e2ea36e36eb9210d2611abb9c1679f8b"),
        AddOnFile(name: "WelcomeTourEmbeddedNote-light.jpg", byteCount: 90840,
                  sha256: "9bbbb0370b9a00524d568b4eb9ceaad7d3f8e98158bee733f699460e1d8eee31"),
        AddOnFile(name: "WelcomeTourEmbeddedPDF-dark.jpg", byteCount: 89128,
                  sha256: "bc2e4a499a1af650ebb23eb751bb6ce28b463c12adac57c2a6c5b76297bcf770"),
        AddOnFile(name: "WelcomeTourEmbeddedPDF-light.jpg", byteCount: 85755,
                  sha256: "9c405201fdfdcb3984108a9b6cc207e85344f9eea0f19ad7a2dfcd80b65ff9e1"),
        AddOnFile(name: "WelcomeTourLibrary-dark.jpg", byteCount: 32935,
                  sha256: "ae85d905052ad5e98b7ad811d96fe405ea289969d4f78d6fdd97d199484f49c0"),
        AddOnFile(name: "WelcomeTourLibrary-light.jpg", byteCount: 32293,
                  sha256: "dc0dc1eb3658f04c047c33497d41695d9e47a626d8065532fdfd4e4cc4c226bc"),
        AddOnFile(name: "WelcomeTourMarkdown-dark.jpg", byteCount: 105343,
                  sha256: "0ea57385720c6f947bb302052ce5d34db97115aa47abef9fa4707e951be4acc2"),
        AddOnFile(name: "WelcomeTourMarkdown-light.jpg", byteCount: 100843,
                  sha256: "45e8c734508ecf2a6cd01fa2f1a60da978bbe979f834146bd9c26244d8ee16f6"),
        AddOnFile(name: "WelcomeTourNewItem-dark.jpg", byteCount: 47038,
                  sha256: "4505f647ebe9da23ee37b6e36f52be5c0b99ad164b1eae0010707c32d66cdb98"),
        AddOnFile(name: "WelcomeTourNewItem-light.jpg", byteCount: 49202,
                  sha256: "797ffd0ec5be95f628a2482808692446cb749e53bd7f67fd1a3d2c08e4d8e15a"),
        AddOnFile(name: "WelcomeTourNewNotebook-dark.jpg", byteCount: 70626,
                  sha256: "4ba1423ff366426790b214cb5d821aaf9597cbb7dc445fbfde5a1b3424da7315"),
        AddOnFile(name: "WelcomeTourNewNotebook-light.jpg", byteCount: 70047,
                  sha256: "6ff86487271d09a622b6c4682d3514cee14d7dd837f52a1e4d250712962467f0"),
        AddOnFile(name: "WelcomeTourNote-dark.jpg", byteCount: 100374,
                  sha256: "a39f08bd88fe0b8da70faec7b08773073d900f2d31ad36a4882de5764df0f4b1"),
        AddOnFile(name: "WelcomeTourNote-light.jpg", byteCount: 99396,
                  sha256: "bab2b731ce88b1274f96e031e7564876eb9d4ba85b5468e1657432c3b3c4aeca"),
        AddOnFile(name: "WelcomeTourPDFFixedBar-dark.jpg", byteCount: 82163,
                  sha256: "9085e73a3d34f13b930af7293b86a5063d09b354deae784ed9fd52bd6546af59"),
        AddOnFile(name: "WelcomeTourPDFFixedBar-light.jpg", byteCount: 78751,
                  sha256: "c91e9c749e9e61b0f71e54e0daf3153da41d88adf676d40106574f0faa179265"),
        AddOnFile(name: "WelcomeTourPDFFloatingPalette-dark.jpg", byteCount: 104592,
                  sha256: "6f620689ec83fbec35265be72b94fb84c95bf44d96934a00252ff7f55bc70427"),
        AddOnFile(name: "WelcomeTourPDFFloatingPalette-light.jpg", byteCount: 99471,
                  sha256: "8057f6975fb9fd64186c01d08528ea518698c7f48d2b7d92bfdec97d0020ee24"),
        AddOnFile(name: "WelcomeTourPencilSettings-dark.jpg", byteCount: 118774,
                  sha256: "fadc581ada89ddefc7db750fea9757a3f479dc06f79d1470c973b1dd688302b6"),
        AddOnFile(name: "WelcomeTourPencilSettings-light.jpg", byteCount: 123089,
                  sha256: "96614f0c5b9892f760e409e2187b5638f1b4def8d93f143efbda36a45b734c7e")
    ]

    private static let macFiles: [AddOnFile] = [
        AddOnFile(name: "WelcomeTourBasesGallery-mac-dark.jpg", byteCount: 181006,
                  sha256: "4dec1d95457815d9748b018802b82cda75a871e4595a19c6419c02c6fa88065b"),
        AddOnFile(name: "WelcomeTourBasesGallery-mac-light.jpg", byteCount: 167484,
                  sha256: "44695d8dee881742d39ab5803740582f771205450371513043f20fd633222510"),
        AddOnFile(name: "WelcomeTourCorePlugins-mac-dark.jpg", byteCount: 183219,
                  sha256: "7023813af727275ab419a8ea8e5953fd3af8f135a6e046a2841c774ac95e3e3d"),
        AddOnFile(name: "WelcomeTourCorePlugins-mac-light.jpg", byteCount: 189597,
                  sha256: "e10f2836f86cba6270bd1ce854ce1c757f9f95e2d2a6751795a1608a619a4f31"),
        AddOnFile(name: "WelcomeTourEmbeddedNote-mac-dark.jpg", byteCount: 143359,
                  sha256: "441c68afff59f66688afb5ef3a98b83e5cc2083d0017f2d493088810338e45e6"),
        AddOnFile(name: "WelcomeTourEmbeddedNote-mac-light.jpg", byteCount: 137385,
                  sha256: "fcf97e1a07ee28910fd2fa5da6ccd0807e913101db2f3d2c4e108fd83e61de6e"),
        AddOnFile(name: "WelcomeTourEmbeddedPDF-mac-dark.jpg", byteCount: 135553,
                  sha256: "8db3bff2033a1cdcfdcac1449e4870abdd057390ef05e19cbd3d5d1fe276bb38"),
        AddOnFile(name: "WelcomeTourEmbeddedPDF-mac-light.jpg", byteCount: 127782,
                  sha256: "b2aa4c8e64903fe4d7b6cc34129ce593ffcd57cd71af071fe0c838ed293d9d97"),
        AddOnFile(name: "WelcomeTourLibrary-mac-dark.jpg", byteCount: 55443,
                  sha256: "1dd44ab3627f0db0b0a7c78aadaa6be1ff203d63ca676d4d32139243ffb7ab45"),
        AddOnFile(name: "WelcomeTourLibrary-mac-light.jpg", byteCount: 53293,
                  sha256: "0bb15c32bd7f67c7d985cce596a3b5a6b83ae4ca42b1b4a1d1cc4a01c96c4f1f"),
        AddOnFile(name: "WelcomeTourMarkdown-mac-dark.jpg", byteCount: 152958,
                  sha256: "957ce19aa03465ca851ffc941cdb0caba2ae69e9d416c85ede5ca53946cced30"),
        AddOnFile(name: "WelcomeTourMarkdown-mac-light.jpg", byteCount: 156314,
                  sha256: "1a388e71a4b91415a691fd6adfe53c7700c3df060eff474a9f303841daf2352a"),
        AddOnFile(name: "WelcomeTourNote-mac-dark.jpg", byteCount: 140678,
                  sha256: "dd66ecf155e379a4fb95ff2af702c24283638101fd640426f76f452f089a59d8"),
        AddOnFile(name: "WelcomeTourNote-mac-light.jpg", byteCount: 142391,
                  sha256: "29e260d18b3bee9f197defbb5b64f97d09e6d7142236c18630858cdb20d3b21d")
    ]
}
