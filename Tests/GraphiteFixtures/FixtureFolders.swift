import Foundation

/// Where the checked-in fixtures are, found once from this file's own place in the
/// repository (`Tests/GraphiteFixtures/`), so that no test counts `deletingLastPathComponent`
/// calls from its own file. A test that changes a fixture works on a copy
/// (`TemporaryVault` in `GraphiteTestSupport` can hold one).
public enum FixtureFolders {
    public static let repositoryRoot = URL(fileURLWithPath: #filePath, isDirectory: false)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The vault of `.base` files and notes the Bases tests run through a real index.
    public static let baseSampleVault = repositoryRoot.appendingPathComponent("Tests/BaseSampleVault", isDirectory: true)

    /// Notes with awkward names, for the tests of name matching.
    public static let namingTestVault = repositoryRoot.appendingPathComponent("Tests/test_vault", isDirectory: true)

    /// A Goodnotes notebook and a Notability note built by the NotebookImport package's own test builders (nothing from a
    /// real notebook): four pages with ink, a picture, an outline entry, a bookmark, a page without paper and a timed
    /// recording; and a two-page note with a recording. With them, typed text (`SyntheticTextNotebooks` in the package's
    /// tests): a Goodnotes page of text boxes, a turned one, a sticky note and an older RTF box, and a Notability note whose
    /// typed text flows onto a second page.
    public static let syntheticNotebooks = repositoryRoot.appendingPathComponent("Tests/SyntheticNotebooks", isDirectory: true)

    /// The vault with a note or a file for every feature, which the release pass opens in every view
    /// (`Tests/ReleaseVault/README.md` lists what each note shows; Docs/Release-test-vault-todo.md).
    public static let releaseVault = repositoryRoot.appendingPathComponent("Tests/ReleaseVault", isDirectory: true)

    /// The Graphite Guide vault of a device ("iPhone", "iPad", "Mac", "iPhone Duo"): notes that show each feature beside its
    /// syntax, which the Guide downloads and opens (`GuideVaultPack`, Docs/Guide-vault-todo.md, section 13).
    public static func guideVault(ofDevice deviceName: String) -> URL {
        repositoryRoot.appendingPathComponent("Guide/Built/\(deviceName)", isDirectory: true)
    }

    /// The guide of the Mac on a Mac, and the iPad's elsewhere.
    public static var guideVault: URL {
        #if os(macOS)
        guideVault(ofDevice: "Mac")
        #else
        guideVault(ofDevice: "iPad")
        #endif
    }

    /// The Mac and iPad application's property lists.
    public static let applicationFolder = repositoryRoot.appendingPathComponent("App", isDirectory: true)

    /// The voice manifest the app ships.
    public static let shippedNeuralVoiceManifest = repositoryRoot.appendingPathComponent("Sources/GraphiteVoices/Resources/NeuralVoices.json")
}
