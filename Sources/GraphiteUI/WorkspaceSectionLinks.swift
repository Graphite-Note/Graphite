/**
 * File: WorkspaceSectionLinks.swift
 * ---------------------------------
 * Layer: UI
 * Description: A note's sections linked from PDF pages: the address a section's picture links to, the picture drawn
 *              from the note as it is now, and opening the section from the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// Obsidian's address of a section, naming the vault by its folder's name as Obsidian's
    /// links do, so Obsidian and other PDF readers follow it as Graphite does.
    func sectionLinkAddress(for link: SectionLink) -> String? {
        link.openingURL(inVaultNamed: title)?.absoluteString
    }

    /// The note a section link names, resolved as a link from the vault's top.
    func notePath(of link: SectionLink) async -> VaultPath? {
        guard let topLevelSource = try? VaultPath("Link.md") else { return nil } // A constant, valid path.
        let target = SectionLink(note: link.note, subpath: nil).target
        return await resolveLink(target.text, from: topLevelSource, isWiki: target.isWiki)
    }

    /// The section a link on a page was made for. An address of an earlier version may be read as a section of `C` where it
    /// was made for the note `C#/Topic` (`SectionLink.otherReadings`): the longest reading that is a note's whole path is
    /// taken, but only where the link as it is read names no note, or a note without such a section. A link that leads
    /// somewhere stays as it is.
    func sectionLinkAsPlaced(_ link: SectionLink) async -> SectionLink {
        guard let otherReading = await firstOtherReadingThatIsANote(of: link) else { return link }
        guard let notePath = await notePath(of: link) else { return otherReading }
        guard let noteText = await currentText(of: notePath) else { return link } // Unread, the note may have the section.
        return link.sectionText(inNoteText: noteText) == nil ? otherReading : link
    }

    private func firstOtherReadingThatIsANote(of link: SectionLink) async -> SectionLink? {
        guard let store else { return nil }
        for reading in link.otherReadings {
            guard let path = reading.wholeNotePath else { continue }
            if (try? await store.regularFileExists(path)) == true { return reading } // A path that cannot be asked about names no note.
        }
        return nil
    }

    /// The section's picture and address, for a page it is dropped on or drawn again on.
    func preparedSectionPicture(for writtenLink: SectionLink) async throws -> PreparedSectionPicture {
        let link = await sectionLinkAsPlaced(writtenLink)
        guard let address = sectionLinkAddress(for: link) else { throw SectionLinkError.vaultNotNamed }
        guard let notePath = await notePath(of: link), let noteText = await currentText(of: notePath) else {
            throw SectionLinkError.noteNotInVault(link.note)
        }
        let picture = try await sectionPicture(for: link, notePath: notePath, noteText: noteText)
        return PreparedSectionPicture(imageData: picture.imageData, widthInPoints: picture.widthInPoints, address: address,
                                      textDigest: SectionLink.textDigest(of: link.sectionText(inNoteText: noteText)))
    }

    /// The digest of the section's text as it is now (`SectionLink.textDigest`); nil when its
    /// note is not in the vault, whose picture is then left as it is.
    func currentSectionTextDigest(for writtenLink: SectionLink) async -> String? {
        let link = await sectionLinkAsPlaced(writtenLink)
        guard let notePath = await notePath(of: link), let noteText = await currentText(of: notePath) else { return nil }
        return SectionLink.textDigest(of: link.sectionText(inNoteText: noteText))
    }

    /// The section's picture, drawn from the note's text as it is now, unsaved changes
    /// included. A section the note no longer has is drawn as Obsidian's message for it.
    private func sectionPicture(for link: SectionLink, notePath: VaultPath, noteText: String) async throws -> SectionPicture {
        guard let vault = ReadingVault(folderAccess?.root, index, store: store) else {
            throw SectionLinkError.noteNotInVault(link.note)
        }
        let configuration = ReadingConfiguration.paperAndSlides(vaultSettings: vaultSettings, preferences: preferences)
        let appearance = NotePDFAppearance(typography: self.appearance.typography, codeColorTheme: preferences.codeColorTheme, accent: accentColor)
        return try await SectionPictureRendering.picture(of: SectionPictureSource(link: link, notePath: notePath, noteText: noteText, vault: vault,
                                                                                      readingConfiguration: configuration, appearance: appearance))
    }

    /// Opens the address of a section a page links to: in this vault beside the PDF, in another
    /// vault as a link from another app opens it.
    func openSectionAddress(_ url: URL) async {
        if let link = SectionLink(openingURL: url), SectionLink.vaultName(ofOpeningURL: url).map(isCurrentVault(named:)) ?? true {
            await openSection(link)
        } else {
            await handle(url)
        }
    }

    /// Opens the section a page links to beside the PDF, which keeps its own tab.
    func openSection(_ writtenLink: SectionLink) async {
        guard let topLevelSource = try? VaultPath("Link.md") else { return } // A constant, valid path.
        let link = await sectionLinkAsPlaced(writtenLink)
        await follow(link.target.text, from: topLevelSource, isWiki: link.target.isWiki, placement: placementBeside)
    }
}
