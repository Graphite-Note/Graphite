import Foundation
import CoreGraphics
import Observation
import GraphiteCore
import GraphiteApple

/// The looks of one vault's folders as the library shows them: Graphite's styles from the
/// vault, Finder's own looks of the folders listed, and the pictures of the folder tiles on
/// screen (a folder's own picture, and on the Mac the system's icon wherever Finder draws the
/// look). A new vault gets a new instance.
@MainActor @Observable
final class LibraryFolderLooks {
    /// Reads a picture of the vault, scaled to a longer side in pixels, off the main actor.
    typealias PictureLoader = @Sendable (VaultPath, _ longerSidePixels: Int) async -> CGImage?

    /// The tile pictures' side in pixels: a 120-point tile at 3x.
    static let tileImagePixels = 384

    private(set) var styles = FolderStyleList()
    /// Finder's looks of the folders listed, read with the listing.
    private(set) var finderLooks: [VaultPath: FinderFolderLook] = [:]
    /// The files behind the icons of the listed folders with a picture, read with their looks.
    private var iconFiles: [VaultPath: FolderIconFiles] = [:]
    /// The pictures of the folder tiles on screen; a tile's picture goes when it scrolls away.
    let tileImages = LibraryTileValues<FolderTileImage>()
    /// The Mac's plain folder, drawn once.
    private(set) var plainFolderIcon: CGImage?

    @ObservationIgnored private let attributes: FinderFolderAttributes?
    /// Folders whose attributes could not be written, as on a provider that refuses them.
    @ObservationIgnored private var unwritableFolders: Set<VaultPath> = []
    /// Reads of Finder's looks are numbered as they begin: only the last one asked for is kept.
    @ObservationIgnored private var startedLookReads = 0
    /// The looks being changed, in any window: what is read of a folder meanwhile is neither its former look nor the new one for certain.
    @ObservationIgnored private let changes: FolderLookChanges
    /// Finder's look of each folder that agreed with its style until another style arrived, as from another device: the
    /// style is the newer one while Finder's look stays this.
    @ObservationIgnored private var looksOlderThanStyles: [VaultPath: FinderFolderLook] = [:]
    /// The folders on screen drawn without their picture, which sync has not brought yet: drawn again with each listing.
    @ObservationIgnored private var foldersMissingTheirPicture: Set<VaultPath> = []
    /// Reads folders' looks off the main actor; a test puts its own here to hold a read back.
    @ObservationIgnored var readLooks: @Sendable (FinderFolderAttributes, [VaultPath]) async -> [VaultPath: FinderFolderLook] = { attributes, folders in
        Dictionary(folders.map { folder in (folder, attributes.look(of: folder)) }, uniquingKeysWith: { first, _ in first })
    }
    @ObservationIgnored private let loadPicture: PictureLoader
    @ObservationIgnored private let appleArt: AppleFolderArt
    /// How many tiles of each folder are on screen. SwiftUI shows a rebuilt grid's tile before
    /// it removes the old one, so a folder's picture goes only when its last tile does.
    @ObservationIgnored private var visibleTileCounts: [VaultPath: Int] = [:]
    /// Folder tiles on screen whose picture waits to be drawn, oldest first.
    @ObservationIgnored private var waitingImages: [VaultPath] = []
    /// The folder whose picture is being drawn now.
    @ObservationIgnored private var folderBeingDrawn: VaultPath?
    /// Whether the plain folder was asked for; it is drawn once, or left to Graphite's drawing when the system gives none.
    @ObservationIgnored private var isPlainFolderIconRequested = false
    /// Draws the waiting pictures one at a time; nil while none waits.
    @ObservationIgnored private var imageTask: Task<Void, Never>?

    init(attributes: FinderFolderAttributes?, appleArt: AppleFolderArt, changes: FolderLookChanges = FolderLookChanges(),
         loadPicture: @escaping PictureLoader) {
        self.attributes = attributes
        self.changes = changes
        self.appleArt = appleArt
        self.loadPicture = loadPicture
        changes.addShownLooks(self)
    }

    /// A look drawn with Apple's folder art, for a preview; the bare picture, or nothing, when
    /// the system gives no art.
    func image(for style: FolderStyle) async -> FolderTileImage? {
        await drawImage(from: .appleArt(style), of: .root, pixels: Self.tileImagePixels)
    }

    /// Apple's folder art in a color, at the icon maker's export size, for its folder templates.
    func folderArt(color: FolderColor?) async -> CGImage? {
        let appleArt = appleArt
        return await Task.detached(priority: .userInitiated) {
            await appleArt.art(for: FolderStyle(color: color), picture: nil, pixels: FolderIconMakerRenders.exportPixels)
        }.value
    }

    func shownLook(of folder: VaultPath) -> ShownFolderLook {
        ShownFolderLook.resolve(stored: styles.style(for: folder), finder: finderLooks[folder] ?? .plain,
                                canWritePictures: FinderFolderAttributes.canWriteCustomIcons, lastIcon: lastIcon(of: folder))
    }

    /// What this device knows of the icon a folder last had, beside the picture its style has now.
    private func lastIcon(of folder: VaultPath) -> LastFolderIcon {
        guard let picture = styles.style(for: folder)?.picture, let files = iconFiles[folder],
              let writtenIcon = changes.writtenIcons.icon(of: folder) else { return .unknown }
        return writtenIcon.lastIcon(besides: picture, files: files)
    }

    /// Remembers the icons that listed folders have beside a picture of Graphite's, where nothing is known of them, and
    /// forgets those of folders whose picture is gone from their style.
    private func noteListedIcons() {
        guard FinderFolderAttributes.canWriteCustomIcons else { return }
        let writtenIcons = changes.writtenIcons
        for (folder, look) in finderLooks where !changes.isUnderWay(for: folder) {
            let writtenIcon = writtenIcons.icon(of: folder)
            guard let picture = styles.style(for: folder)?.picture else {
                if writtenIcon != nil { writtenIcons.setIcon(nil, of: folder) }
                continue
            }
            guard look.showsCustomIconFile, let files = iconFiles[folder], writtenIcon?.isOfFolder(files) != true else { continue }
            writtenIcons.setIcon(WrittenFolderIcon(picture, files: files, isWrittenHere: false), of: folder)
        }
    }

    /// The listed folders whose style and attributes differ, and what brings them together.
    /// A folder whose attributes could not be written is not tried again while this vault is open.
    func reconciliations() -> [(folder: VaultPath, action: FolderLookReconciliation)] {
        guard attributes != nil else { return [] }
        return finderLooks.keys.sorted().compactMap { folder in
            let action = reconciliation(of: folder)
            return action == .none ? nil : (folder, action)
        }
    }

    /// What brings one listed folder's style and attributes together as they are known now. Nothing while its look is being
    /// changed: the style is saved before the attributes are written, so the former look would pass for one changed in Finder.
    func reconciliation(of folder: VaultPath) -> FolderLookReconciliation {
        guard attributes != nil, !unwritableFolders.contains(folder), !changes.isUnderWay(for: folder),
              let finder = finderLooks[folder] else { return .none }
        let stored = styles.style(for: folder)
        let action = FolderLookReconciliation.action(stored: stored, finder: finder, canWritePictures: FinderFolderAttributes.canWriteCustomIcons,
                                                      lastIcon: lastIcon(of: folder))
        if case .adoptFinderLook = action, let stored, looksOlderThanStyles[folder] == finder { return .writeAttributes(stored) }
        return action
    }

    /// Called before a chosen look is saved, and `endLookChange` once it is written: a listing leaves the folder alone in between.
    func beginLookChange(of folder: VaultPath) { changes.begin(for: folder) }

    func endLookChange(of folder: VaultPath) { changes.end(for: folder) }

    /// The colors of a folder's tags, as Finder and Files show them as dots beside its name.
    func tagColors(of folder: VaultPath) -> [FolderColor] {
        (finderLooks[folder]?.tags ?? []).compactMap { tag in tag.color?.folderColor }
    }

    func replaceStyles(_ newStyles: FolderStyleList) {
        guard newStyles != styles else { return }
        let changedFolders = Set(styles.styles.keys).union(newStyles.styles.keys)
            .filter { folder in styles.style(for: folder) != newStyles.style(for: folder) }
        for folder in changedFolders where !changes.isUnderWay(for: folder) && looksOlderThanStyles[folder] == nil && reconciliation(of: folder) == .none {
            looksOlderThanStyles[folder] = finderLooks[folder]
        }
        // A picture taken from a folder is written there anew when it is chosen again.
        for folder in changedFolders where newStyles.style(for: folder)?.picture == nil { changes.writtenIcons.setIcon(nil, of: folder) }
        styles = newStyles
        redrawImages(of: changedFolders)
    }

    /// Reads Finder's looks of the listed folders off the main actor: three small reads of
    /// metadata each, which never download a file.
    func readFinderLooks(of folders: [VaultPath]) async {
        guard let attributes else { return }
        startedLookReads += 1
        let lookRead = startedLookReads
        let readLooks = readLooks
        var looks: [VaultPath: FinderFolderLook] = [:], files: [VaultPath: FolderIconFiles] = [:]
        let foldersWithPictures = FinderFolderAttributes.canWriteCustomIcons ? Set(folders.filter { folder in styles.style(for: folder)?.picture != nil }) : []
        var unreadFolders = folders
        while !unreadFolders.isEmpty {
            let foldersToRead = unreadFolders, changesEndedBefore = changes.endedCount
            let (looksNow, filesNow) = await Task.detached(priority: .userInitiated) {
                (await readLooks(attributes, foldersToRead), Self.iconFiles(of: foldersToRead.filter(foldersWithPictures.contains), attributes: attributes))
            }.value
            guard lookRead == startedLookReads else { return }
            looks.merge(looksNow) { _, newer in newer }
            files.merge(filesNow) { _, newer in newer }
            // A look written during the read may have been read as it was before, which would bring the former look back.
            unreadFolders = foldersToRead.filter { folder in changes.hasEnded(for: folder, since: changesEndedBefore) }
        }
        // What is read during a change can be half written: the look known stays until the change ends and gives its own.
        for folder in folders where changes.isUnderWay(for: folder) {
            if let knownLook = finderLooks[folder] {
                looks[folder] = knownLook
                files[folder] = iconFiles[folder]
            }
        }
        // The looks of a large folder left meanwhile must not take the place of those of the folder shown now.
        guard lookRead == startedLookReads else { return }
        if files != iconFiles { iconFiles = files }
        redrawImages(of: foldersMissingTheirPicture)
        defer { noteListedIcons() }
        guard looks != finderLooks else { return }
        let changedFolders = Set(looks.keys).union(finderLooks.keys).filter { folder in looks[folder] != finderLooks[folder] }
        finderLooks = looks
        for folder in changedFolders { looksOlderThanStyles[folder] = nil }
        redrawImages(of: changedFolders)
    }

    private nonisolated static func iconFiles(of folders: [VaultPath], attributes: FinderFolderAttributes) -> [VaultPath: FolderIconFiles] {
        var iconFiles: [VaultPath: FolderIconFiles] = [:]
        for folder in folders { iconFiles[folder] = attributes.iconFiles(of: folder) }
        return iconFiles
    }

    /// Another window wrote this look: what this one last listed is older.
    func take(_ look: FinderFolderLook, of folder: VaultPath, styles newStyles: FolderStyleList) {
        guard finderLooks[folder] != nil else { return }
        finderLooks[folder] = look
        replaceStyles(newStyles)
        looksOlderThanStyles[folder] = nil
        // The system's icon changes even when the look reads the same, as with a new picture.
        redrawImages(of: [folder])
    }

    /// Writes a folder's look where Finder and the Files app read it, then reads back what
    /// they show now. Returns false when the write failed; a picture sync has not brought yet waits for another listing.
    func writeFinderLook(_ style: FolderStyle?, of folder: VaultPath) async -> Bool {
        guard let attributes else { return true }
        beginLookChange(of: folder)
        defer { endLookChange(of: folder) }
        let colorTagNames = FinderFolderAttributes.colorTagNames()
        let previousWrite = changes.lastWrite
        let write = Task.detached(priority: .userInitiated) {
            // In the order they were chosen: a picture takes longer to write than the plain folder chosen after it.
            _ = await previousWrite?.value
            let currentLook = attributes.look(of: folder)
            if let style, attributes.isWaitingForPicture(of: style, look: currentLook) {
                return WrittenLook(isWritten: true, look: currentLook, iconFiles: nil)
            }
            let change = FinderFolderLookChange.change(for: style, from: currentLook, colorTagNames: colorTagNames)
            let isWritten = (try? attributes.write(change, to: folder)) != nil // The caller reports a failed write.
            return WrittenLook(isWritten: isWritten, look: attributes.look(of: folder),
                               iconFiles: style?.picture == nil ? nil : attributes.iconFiles(of: folder))
        }
        changes.lastWrite = write
        let written = await write.value
        let isWritten = written.isWritten, look = written.look
        iconFiles[folder] = written.iconFiles
        if isWritten { rememberIcon(of: style, writtenAs: written, on: folder) }
        if finderLooks[folder] != look {
            finderLooks[folder] = look
        }
        looksOlderThanStyles[folder] = nil
        if !isWritten { unwritableFolders.insert(folder) }
        changes.showWrittenLook(look, of: folder, writtenBy: self)
        // The system's icon changes even when the look reads the same, as with a new picture.
        redrawImages(of: [folder])
        return isWritten
    }

    private func rememberIcon(of style: FolderStyle?, writtenAs written: WrittenLook, on folder: VaultPath) {
        guard FinderFolderAttributes.canWriteCustomIcons else { return }
        var writtenIcon: WrittenFolderIcon?
        if let picture = style?.picture, let files = written.iconFiles, written.look.showsCustomIconFile {
            writtenIcon = WrittenFolderIcon(picture, files: files, isWrittenHere: true)
        }
        changes.writtenIcons.setIcon(writtenIcon, of: folder)
    }

    // MARK: Tile pictures

    /// The folder's own picture as its tile shows it, when one is drawn.

    func tileAppeared(_ folder: VaultPath) {
        visibleTileCounts[folder, default: 0] += 1
        requestImage(of: folder)
    }

    func tileDisappeared(_ folder: VaultPath) {
        let remainingTiles = max(visibleTileCounts[folder, default: 0] - 1, 0)
        visibleTileCounts[folder] = remainingTiles == 0 ? nil : remainingTiles
        guard remainingTiles == 0 else { return }
        waitingImages.removeAll { waitingFolder in waitingFolder == folder }
        foldersMissingTheirPicture.remove(folder)
        tileImages[folder] = nil
    }

    /// Whether the folder's picture is asked for and not drawn yet. Not observed: the tile is told when the picture is there, or
    /// that there is none.
    func isReadingPicture(of folder: VaultPath) -> Bool { waitingImages.contains(folder) || folderBeingDrawn == folder }

    private func isVisible(_ folder: VaultPath) -> Bool { visibleTileCounts[folder] != nil }

    /// What a tile's picture is drawn from: the system's icon wherever Finder and Files draw
    /// the look, Apple's art for a look Graphite draws; nil for a plain folder, which shares one.
    private func imageSource(of folder: VaultPath) -> FolderTileImageSource? {
        switch shownLook(of: folder) {
        case .drawnByFinder: .systemIcon
        case .drawnByGraphite(let style): .appleArt(style)
        case .plain: nil
        }
    }

    /// Draws again the pictures of folders whose look changed; the old picture shows until then.
    private func redrawImages(of changedFolders: Set<VaultPath>) {
        for folder in changedFolders where isVisible(folder) {
            waitingImages.removeAll { waitingFolder in waitingFolder == folder }
            if imageSource(of: folder) == nil { tileImages[folder] = nil } else { requestImage(of: folder, redrawing: true) }
        }
    }

    /// Queues a tile's picture, and on the Mac draws the plain folder once.
    private func requestImage(of folder: VaultPath, redrawing: Bool = false) {
        if imageSource(of: folder) != nil {
            guard redrawing || !tileImages.paths.contains(folder), !waitingImages.contains(folder) else { return }
            waitingImages.append(folder)
        } else if isPlainFolderIconRequested {
            return
        }
        guard imageTask == nil else { return }
        imageTask = Task { [weak self] in
            await self?.drawImagesUntilNoneWaits()
            self?.imageTask = nil
        }
    }

    private func drawImagesUntilNoneWaits() async {
        let pixels = Self.tileImagePixels
        if !isPlainFolderIconRequested {
            isPlainFolderIconRequested = true
            plainFolderIcon = await Task.detached(priority: .userInitiated) { await FinderFolderAttributes.plainFolderIcon(pixels: pixels) }.value
        }
        while !waitingImages.isEmpty, !Task.isCancelled {
            let folder = waitingImages.removeFirst()
            guard let source = imageSource(of: folder) else { continue }
            folderBeingDrawn = folder
            let image = await drawImage(from: source, of: folder, pixels: pixels)
            folderBeingDrawn = nil
            // A tile that scrolled away, or whose look changed while it was drawn, waits again or needs none.
            if isVisible(folder), !waitingImages.contains(folder) { tileImages[folder] = image }
        }
    }

    private func drawImage(from source: FolderTileImageSource, of folder: VaultPath, pixels: Int) async -> FolderTileImage? {
        switch source {
        case .systemIcon:
            guard let attributes else { return nil }
            let icon = await Task.detached(priority: .userInitiated) { await attributes.systemIcon(of: folder, pixels: pixels) }.value
            return icon.map(FolderTileImage.appleArt)
        case .appleArt(let style):
            let picture: CGImage? = if let picturePath = style.picture?.path { await loadPicture(picturePath, pixels) } else { nil }
            if style.picture != nil, picture == nil { foldersMissingTheirPicture.insert(folder) } else { foldersMissingTheirPicture.remove(folder) }
            return await drawArt(for: style, picture: picture, pixels: pixels)
        }
    }

    private func drawArt(for style: FolderStyle, picture: CGImage?, pixels: Int) async -> FolderTileImage? {
        let appleArt = appleArt
        let art = await Task.detached(priority: .userInitiated) { await appleArt.art(for: style, picture: picture, pixels: pixels) }.value
        return art.map(FolderTileImage.appleArt) ?? picture.map(FolderTileImage.picture)
    }
}

/// What a folder tile's picture is drawn from.
enum FolderTileImageSource: Equatable {
    /// The system's own icon of the folder, as Finder and the Files app draw it.
    case systemIcon
    /// A look Graphite draws, made from Apple's folder art.
    case appleArt(FolderStyle)
}

/// A folder tile's picture.
enum FolderTileImage {
    /// The whole folder in Apple's art, with its look.
    case appleArt(CGImage)
    /// Only the folder's own picture, for Graphite's drawing where the system gave no art.
    case picture(CGImage)
}
