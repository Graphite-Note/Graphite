/**
 * File: LibraryMixedFolder.swift
 * ------------------------------
 * Layer: Tests
 * Description: A made-up vault folder holding every kind of tile the library draws, for the hosted tests of its grid:
 *              folders with colors, symbols, emoji and pictures, written notes, pictures, PDFs, and files without a preview.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import UIKit
import GraphiteCore

/// Writes folders and files with made-up content into a vault.
enum LibraryMixedFolder {
    /// How many of each kind of tile a folder holds.
    struct Counts {
        var folders = 0
        var notes = 0
        var pictures = 0
        var documents = 0

        var total: Int { folders + notes + pictures + documents }
    }

    /// The looks given to folders in turn; the first is a plain folder.
    static let folderStyles: [FolderStyle?] = [
        nil, FolderStyle(color: .green, mark: .symbol("flask")), FolderStyle(color: .orange), FolderStyle(color: .purple, mark: .emoji("🎓")),
        FolderStyle(color: .red, mark: .symbol("heart.fill")), FolderStyle(color: .yellow, mark: .symbol("star.fill")),
        FolderStyle(color: .teal), FolderStyle(mark: .symbol("book.closed")), FolderStyle(color: .gray), FolderStyle(color: .pink, mark: .emoji("🚀"))
    ]

    /// Writes `counts` tiles into the vault's folder `folderName`, the names of some long enough for two lines.
    static func write(_ counts: Counts, into folderName: String, ofVaultAt vault: URL) throws {
        let folder = vault.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for folderNumber in 0..<counts.folders {
            let name = String(format: folderNumber.isMultiple(of: 3) ? "Folder %04d with a name of two lines" : "Folder %04d", folderNumber)
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: true)
        }
        for noteNumber in 0..<counts.notes {
            let name = String(format: noteNumber.isMultiple(of: 4) ? "Lecture %04d on the made-up theory of tiles" : "Lecture %04d", noteNumber)
            try Data(noteText(numbered: noteNumber).utf8).write(to: folder.appendingPathComponent(name + ".md"))
        }
        for pictureNumber in 0..<counts.pictures {
            let name = String(format: "Picture %04d.png", pictureNumber)
            try pictureData(numbered: pictureNumber).write(to: folder.appendingPathComponent(name))
        }
        for documentNumber in 0..<counts.documents {
            let name = String(format: "Script %04d.pdf", documentNumber)
            try documentData(numbered: documentNumber).write(to: folder.appendingPathComponent(name))
        }
    }

    /// Gives the folders of `folderName` the looks of `folderStyles` in turn, as choosing them in the library does.
    static func styleFolders(in folderName: String, count: Int, store: VaultStore) async throws {
        let paths = try (0..<count).map { folderNumber in
            try VaultPath(folderName + "/" + String(format: folderNumber.isMultiple(of: 3) ? "Folder %04d with a name of two lines" : "Folder %04d", folderNumber))
        }
        try await style(paths, store: store)
    }

    /// Gives the folders "Folder 000", "Folder 001"… of the vault's root the looks of `folderStyles` in turn.
    static func styleRootFolders(count: Int, store: VaultStore) async throws {
        try await style(try (0..<count).map { folderNumber in try VaultPath(String(format: "Folder %03d", folderNumber)) }, store: store)
    }

    private static func style(_ paths: [VaultPath], store: VaultStore) async throws {
        _ = try await store.updateFolderStyles { @Sendable styles in
            for (folderNumber, path) in paths.enumerated() { styles.setStyle(folderStyles[folderNumber % folderStyles.count], for: path) }
        }
    }

    /// A note as a person writes one: headings, wrapped paragraphs, lists, tasks, a quote, a callout and code.
    static func noteText(numbered noteNumber: Int) -> String {
        """
        # Lecture \(noteNumber)

        The *first* paragraph of a made-up lecture, long enough to **wrap** over several lines of the page as the library draws it.

        ## What is covered

        - Tiles, their `pictures` and their names
        - Rows, which appear while the folder is scrolled
            - and a nested item, longer than one line of the page
        1. A numbered item

        - [x] A finished task
        - [ ] A task still open

        > A quoted sentence that somebody made up for this page of the lecture.

        > [!tip] A callout with a title
        > Its text.

        ```swift
        let tileCount = \(noteNumber)
        print(tileCount)
        ```

        ---

        ### The end

        A last paragraph, ~~struck~~ and [linked](https://example.com), whose lines fall below the page's bottom edge.
        """
    }

    private static func pictureData(numbered pictureNumber: Int) -> Data {
        let size = pictureNumber.isMultiple(of: 2) ? CGSize(width: 400, height: 300) : CGSize(width: 300, height: 400)
        return renderer(size: size).pngData { context in draw(numbered: pictureNumber, size: size, in: context) }
    }

    private static func documentData(numbered documentNumber: Int) -> Data {
        let page = CGRect(x: 0, y: 0, width: 420, height: 595)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            draw(numbered: documentNumber, size: page.size, in: context)
        }
    }

    private static func renderer(size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    private static func draw(numbered number: Int, size: CGSize, in context: UIGraphicsRendererContext) {
        UIColor(hue: CGFloat(number % 12) / 12, saturation: 0.35, brightness: 0.95, alpha: 1).setFill()
        context.fill(CGRect(origin: .zero, size: size))
        let text = NSAttributedString(string: "Made up \(number)", attributes: [.font: UIFont.boldSystemFont(ofSize: 40), .foregroundColor: UIColor.darkGray])
        text.draw(at: CGPoint(x: 24, y: 24))
    }
}
#endif
