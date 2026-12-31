/**
 * File: EditorContextMenuPageLook.swift
 * -------------------------------------
 * Layer: UI
 * Description: Insert › Icon… and Banner in the note's menus, the slash list and the editor's right-click menu: the Mac had
 *              no way to add an icon or a cover above a note's title, which the iPhone and the iPad offer under it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

extension EditorContextMenuContent {
    /// The icon and the cover above the note's title, as Notion's page offers them: Icon… opens the icon picker, Banner
    /// the picture's sources.
    static func pageLookEntries(actions: EditorContextMenuActions) -> [EditorContextMenuEntry] {
        guard let addIcon = actions.addIcon, let addCover = actions.addCover else { return [] }
        let coverSources: [EditorContextMenuEntry] = NoteCoverSource.allCases.map { source in
            var entry = EditorContextMenuEntry.action(source.title, source.systemImage) { addCover(source) }
            entry.titleOutsideSubmenu = source.titleNamingTheCover
            entry.otherName = "cover"
            return entry
        }
        return [.group([.action("Icon…", PageLookKind.icon.systemImage) { addIcon() },
                        .submenu("Banner", PageLookKind.cover.systemImage, coverSources)])]
    }
}
