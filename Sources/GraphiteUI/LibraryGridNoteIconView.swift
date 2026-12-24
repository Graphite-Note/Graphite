/**
 * File: LibraryGridNoteIconView.swift
 * -----------------------------------
 * Layer: UI
 * Description: A note's icon beside its name in a cell of the library's grid, as `NoteIconImage` draws it elsewhere: an emoji,
 *              an SF Symbol in the secondary color, or a picture once it is read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import UIKit
import GraphiteCore

/// One note's icon. The view is given to other notes as its cell is; a picture read for the note before is not shown.
final class LibraryGridNoteIconView: UIView {
    private let label = UILabel()
    private let imageView = UIImageView()
    private(set) var icon: NoteIcon?
    /// Reads the picture of a picture icon; ended when the view shows another icon.
    private var pictureTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        label.font = .systemFont(ofSize: LibraryGridTileMetrics.noteIconPointSize)
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = .secondaryLabel
        addSubview(label)
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { nil }

    deinit { pictureTask?.cancel() }

    /// The size an icon takes beside a name; nil for none, and for a symbol name the system does not have.
    static func size(of icon: NoteIcon?) -> CGSize? {
        let pointSize = LibraryGridTileMetrics.noteIconPointSize
        switch icon {
        case .emoji(let emoji):
            let size = (emoji as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: pointSize)])
            return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
        case .symbol(let systemName): return symbolImage(named: systemName)?.size
        case .picture: return CGSize(width: pointSize, height: pointSize)
        case nil: return nil
        }
    }

    private static func symbolImage(named systemName: String) -> UIImage? {
        UIImage(systemName: systemName, withConfiguration: UIImage.SymbolConfiguration(pointSize: LibraryGridTileMetrics.noteIconPointSize))
    }

    /// How far the icon's baseline, which stands on the name's first one, is above its lower edge.
    static func baselineFromBottom(of icon: NoteIcon) -> CGFloat {
        switch icon {
        case .emoji: -UIFont.systemFont(ofSize: LibraryGridTileMetrics.noteIconPointSize).descender
        case .symbol(let systemName): symbolImage(named: systemName)?.baselineOffsetFromBottom ?? 0
        case .picture: 0
        }
    }

    /// Shows `icon`, nothing for nil; `catalog` reads the picture of a picture icon.
    func show(_ newIcon: NoteIcon?, from catalog: NoteIconCatalog?) {
        guard newIcon != icon else { return }
        icon = newIcon
        pictureTask?.cancel()
        pictureTask = nil
        label.text = nil
        imageView.image = nil
        switch newIcon {
        case .emoji(let emoji): label.text = emoji
        case .symbol(let systemName): imageView.image = Self.symbolImage(named: systemName)
        case .picture(let source): readPicture(source, from: catalog)
        case nil: break
        }
        setNeedsLayout()
    }

    private func readPicture(_ source: NoteBanner.Source, from catalog: NoteIconCatalog?) {
        guard let catalog, let location = catalog.pictureLocation(of: source) else { return }
        pictureTask = Task { [weak self] in
            let picture = try? await catalog.pictures.picture(at: location) // Unreadable: no icon, as an unknown symbol.
            guard !Task.isCancelled, let self, let picture else { return }
            imageView.image = UIImage(cgImage: picture.image)
            imageView.alpha = 0
            UIView.animate(GraphiteMotion.spring(for: .control)) { self.imageView.alpha = 1 }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        imageView.frame = bounds
    }
}
#endif
