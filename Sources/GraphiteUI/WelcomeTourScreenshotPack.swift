/**
 * File: WelcomeTourScreenshotPack.swift
 * -------------------------------------
 * Layer: UI
 * Description: The welcome tour's pictures as a pack: the files each platform takes and the commit they come from.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The welcome tour's screenshots (`AddOnPack`), there when Graphite is first installed and removable in
/// Settings. iPad and iPhone get the iPad pictures (3142 KB) as the On-Demand Resources tag
/// `onDemandResourcesTag`, one of the App Store's initial install tags. macOS has no On-Demand Resources,
/// and a file in the signed app's bundle cannot be removed, so the Mac downloads its own (1966 KB) from the
/// repository at the first launch, while the last vault reopens (`fetchesPicturesAtLaunch`;
/// `Docs/App-size-todo.md`, section 2). Where the tag is not there, as in a build run from Xcode without its
/// host or once iOS took the space back and cannot download it again, iOS downloads the pack the same way.
/// The files are `AddOns/WelcomeTour` of the repository at `revision`, and the iOS project's resources;
/// `scripts/check-add-on-packs.py` checks that this list matches both.
enum WelcomeTourScreenshotPack {
    static let revision = "e0b4289171a12ac03289249c64e73156dbd5d38c"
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
        AddOnFile(name: "WelcomeTourBasesGallery-dark.jpg", byteCount: 190769,
                  sha256: "ebd9563413c1cfee8c2206fea63ddc81a6beadf26f7fd357f99fd07c31e0c010"),
        AddOnFile(name: "WelcomeTourBasesGallery-light.jpg", byteCount: 182331,
                  sha256: "d330279c90de6697fe40f6cc557647b7fcd4ee26c750b108b9c74a6cb233511a"),
        AddOnFile(name: "WelcomeTourCorePlugins-dark.jpg", byteCount: 128205,
                  sha256: "0d801662ef105be3fef994fde6e2927dc7634b0daeb87c7d925051a491d45e68"),
        AddOnFile(name: "WelcomeTourCorePlugins-light.jpg", byteCount: 140055,
                  sha256: "2932065257aec793e83aee51a5290501f156f0f8817f8e4bd53bd0b939ba2981"),
        AddOnFile(name: "WelcomeTourDrawingCanvas-dark.jpg", byteCount: 72878,
                  sha256: "2004ab21b98ec3f8b9b1e2449549f78488c35623ab1315f3839571629f889ee6"),
        AddOnFile(name: "WelcomeTourDrawingCanvas-light.jpg", byteCount: 72532,
                  sha256: "64a88c2356d27760fb7d718a36b15ac4968b6455bcd799c25fb5bda39212d1ae"),
        AddOnFile(name: "WelcomeTourDrawingInNote-dark.jpg", byteCount: 112898,
                  sha256: "9d5ebb64a273d1493f8312bec6696445525322b789bf5ca80c237b148644488f"),
        AddOnFile(name: "WelcomeTourDrawingInNote-light.jpg", byteCount: 101978,
                  sha256: "f82640cd144497f626a331625978043a24e38119f473baa5c361225f0fe6946c"),
        AddOnFile(name: "WelcomeTourEmbeddedNote-dark.jpg", byteCount: 134929,
                  sha256: "17a6311e0971b3d89a54e606c2e22bb687b0a2e4c8859819af0305afefd85918"),
        AddOnFile(name: "WelcomeTourEmbeddedNote-light.jpg", byteCount: 130989,
                  sha256: "9bc338ef4871d6731b98ceaecf1bdec3a689be4b9c2c9f10f33b90d80b7196a2"),
        AddOnFile(name: "WelcomeTourEmbeddedPDF-dark.jpg", byteCount: 103785,
                  sha256: "0b476f8d25b3f13ef440a3595e485446be8a2334a4eecc44bdb1cb008e06bbfd"),
        AddOnFile(name: "WelcomeTourEmbeddedPDF-light.jpg", byteCount: 99736,
                  sha256: "1eb57d48422feecde9d2b69d70325f598306631c3237bde423a2fba383d344fe"),
        AddOnFile(name: "WelcomeTourLibrary-dark.jpg", byteCount: 50145,
                  sha256: "b8b251f0348c2ff81b1fa24feb8c15adde61bf120d0576f18e2797265f2d70c0"),
        AddOnFile(name: "WelcomeTourLibrary-light.jpg", byteCount: 49232,
                  sha256: "58f982784a140bc5f3fbd925ecfb1bf612bee69eba3be5127baa45e9d3dbc0e0"),
        AddOnFile(name: "WelcomeTourMarkdown-dark.jpg", byteCount: 117847,
                  sha256: "3510074bbae97f1cca6e184a26c339a4e65b67907ec05b48bf54a9ddba7e0411"),
        AddOnFile(name: "WelcomeTourMarkdown-light.jpg", byteCount: 113710,
                  sha256: "d5df82a5b303c11bd1a441755b406fd38e7cb54888751a4000c659e68a1f894e"),
        AddOnFile(name: "WelcomeTourNewItem-dark.jpg", byteCount: 60127,
                  sha256: "b98c28cad7b8b9338dbf931fa1e56d295f78f23c1b135cccc63cccaebaf93071"),
        AddOnFile(name: "WelcomeTourNewItem-light.jpg", byteCount: 62810,
                  sha256: "d56d5d03768ab50fd45762edbb9150f2b8c062c23381f844987e3aea7362b06a"),
        AddOnFile(name: "WelcomeTourNewNotebook-dark.jpg", byteCount: 79609,
                  sha256: "ce0e4bc39ffb9117927d697b9a258c5ea3eb08211923ea3cdeeef660c738b25f"),
        AddOnFile(name: "WelcomeTourNewNotebook-light.jpg", byteCount: 76508,
                  sha256: "204c0be1e24bfc587e1f94d46228183909299f47c5cfd392ca50e829fc312bd9"),
        AddOnFile(name: "WelcomeTourNote-dark.jpg", byteCount: 127692,
                  sha256: "bf8a4165dd8f5879b3079b2ef5bbc979d3b688594fe7e1f3f49b1ca7d858c81b"),
        AddOnFile(name: "WelcomeTourNote-light.jpg", byteCount: 126845,
                  sha256: "e65d3a6ebe25b6d37df2394517af6d53f18e875f39c1bd03e1ffd420d9120344"),
        AddOnFile(name: "WelcomeTourPDFFixedBar-dark.jpg", byteCount: 123145,
                  sha256: "0e1b158122c271a676f04bf0290ec096085e81b0a6620fe1afcb460be43d96e4"),
        AddOnFile(name: "WelcomeTourPDFFixedBar-light.jpg", byteCount: 121974,
                  sha256: "03b22414c5bed2f7f6c97a5d1eefc4240a6b7e8b3113737d9211d0d6888be526"),
        AddOnFile(name: "WelcomeTourPDFFloatingPalette-dark.jpg", byteCount: 127777,
                  sha256: "e61b6c895e004e495e29c8d6919b9eea5d52d795c016633b4417fa3f48691441"),
        AddOnFile(name: "WelcomeTourPDFFloatingPalette-light.jpg", byteCount: 123200,
                  sha256: "3d08471bf5fc94d171455ffaea115c0a4448769e773af8c255e2b3bf417291d8"),
        AddOnFile(name: "WelcomeTourPencilSettings-dark.jpg", byteCount: 155655,
                  sha256: "e0dcf42f9ab0752bea4a2c511fbba8edc22aa6ac4d5b890f7a0a0347436687cb"),
        AddOnFile(name: "WelcomeTourPencilSettings-light.jpg", byteCount: 155089,
                  sha256: "f7546193cb6bc5338e632bfe2c4ed7b25d6363b53dddfb42fa8bbc6c46b12873")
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
