/**
 * File: NoteAdditionsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: When the phone's Add Property under a note's title shows, which devices draw the cover and the icon
 *              above the title while editing, the icon and the cover as kinds of Add Property, how a date chip shows and
 *              stores a date, a rename in the Properties panel's own list, and the values the panel shows while read-only.
 *              Return on the icon's or the cover's name in the Mac's and the iPad's Add Property field.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NoteAdditionsTests: XCTestCase {
    func testOnlyANoteWithoutFrontmatterOffersAddPropertyUnderItsTitle() {
        let atStart = NSRange(location: 0, length: 0)
        XCTAssertTrue(NoteTitleAddPropertyOffer.isOffered(noteText: "", selection: atStart, isTyping: false))
        XCTAssertTrue(NoteTitleAddPropertyOffer.isOffered(noteText: "\n  \n", selection: atStart, isTyping: false))
        XCTAssertFalse(NoteTitleAddPropertyOffer.isOffered(noteText: "---\nicon: 🌍\n---\n", selection: atStart, isTyping: false),
                       "a note with properties has the panel's own Add Property")
        XCTAssertFalse(NoteTitleAddPropertyOffer.isOffered(noteText: "---\n---\n", selection: atStart, isTyping: true))
    }

    func testANoteWithTextOffersAddPropertyOnlyWithTheKeyboardAtItsStart() {
        let note = "Day one."
        XCTAssertFalse(NoteTitleAddPropertyOffer.isOffered(noteText: note, selection: NSRange(location: 0, length: 0), isTyping: false),
                       "a note opened with its cursor at the start does not")
        XCTAssertTrue(NoteTitleAddPropertyOffer.isOffered(noteText: note, selection: NSRange(location: 0, length: 0), isTyping: true))
        XCTAssertFalse(NoteTitleAddPropertyOffer.isOffered(noteText: note, selection: NSRange(location: 3, length: 0), isTyping: true))
        XCTAssertFalse(NoteTitleAddPropertyOffer.isOffered(noteText: note, selection: NSRange(location: 0, length: 0), isTyping: true, isBesidePictures: true),
                       "A tap above the note's first photos leaves them where they are.")
        XCTAssertFalse(NoteTitleAddPropertyOffer.isOffered(noteText: note, selection: NSRange(location: 0, length: 3), isTyping: true))
    }

    /// Every device draws the cover and the icon while editing (the iPad since HUNT-411, the Mac since 2026-12-14); only the
    /// phone adds properties under the title.
    func testOnlyThePhoneAddsPropertiesUnderTheTitle() {
        XCTAssertTrue(NoteAdditionActions.offersPhonePropertyEditing(on: .phone))
        XCTAssertFalse(NoteAdditionActions.offersPhonePropertyEditing(on: .pad), "the iPad's panel has its own Add Property and long press")
        XCTAssertFalse(NoteAdditionActions.offersPhonePropertyEditing(on: .mac))
    }

    func testTheIconAndTheCoverAreOfferedOnlyWhileTheNoteHasNone() {
        XCTAssertEqual(PageLookKind.offered(for: []), [.icon, .cover])
        XCTAssertEqual(PageLookKind.offered(for: [NoteProperty(key: "Icon", value: .text("🌍"))]), [.cover])
        XCTAssertEqual(PageLookKind.offered(for: [NoteProperty(key: "banner", value: .text("[[beach.jpg]]"))]), [.icon])
        XCTAssertEqual(PageLookKind.offered(for: [NoteProperty(key: "icon", value: .empty), NoteProperty(key: "banner", value: .text(""))]),
                       [.icon, .cover], "an empty icon or cover can still be given one")
        XCTAssertEqual(PageLookKind.icon.propertyKey, "icon")
        XCTAssertEqual(PageLookKind.cover.propertyKey, "banner")
    }

    func testTheIconAndTheCoverAreFoundByTheirNames() {
        XCTAssertTrue(PageLookKind.icon.isFound(by: ""))
        XCTAssertTrue(PageLookKind.icon.isFound(by: "Emo"))
        XCTAssertTrue(PageLookKind.cover.isFound(by: "ban"))
        XCTAssertFalse(PageLookKind.cover.isFound(by: "due"))
        XCTAssertTrue(PageLookKind.cover.isNamed(" Cover "))
        XCTAssertFalse(PageLookKind.cover.isNamed("cov"))
    }

    func testReturnOnTheIconsOrTheCoversNameChoosesThemAndOtherwiseAddsWhatWasTyped() {
        let both: [PageLookKind] = [.icon, .cover]
        XCTAssertEqual(PropertyAddRows.submittedChoice(typed: "icon", writtenNames: [], pageLooks: both), .icon)
        XCTAssertEqual(PropertyAddRows.submittedChoice(typed: "banner", writtenNames: [], pageLooks: both), .cover(.photos))
        XCTAssertEqual(PropertyAddRows.submittedChoice(typed: "due", writtenNames: [], pageLooks: both),
                       .property(PropertyAddition(name: "due", kind: nil)))
        XCTAssertEqual(PropertyAddRows.submittedChoice(typed: "icon", writtenNames: [], pageLooks: []),
                       .property(PropertyAddition(name: "icon", kind: nil)), "where the note does not draw an icon it is a text property")
    }

    /// The Mac's and the iPad's name field: Return on the cover's name opens the Mac's files, Photos on the iPad; another
    /// name is left to the field's own Return.
    func testReturnInTheMacsAndTheIPadsFieldOnTheIconsOrTheCoversNameChoosesThem() {
        let both: [PageLookKind] = [.icon, .cover]
        XCTAssertEqual(PropertyAddRows.pageLookChoice(typed: "Banner", pageLooks: both, on: .mac), .cover(.files))
        XCTAssertEqual(PropertyAddRows.pageLookChoice(typed: "banner", pageLooks: both, on: .pad), .cover(.photos))
        XCTAssertEqual(PropertyAddRows.pageLookChoice(typed: "emoji", pageLooks: both, on: .mac), .icon)
        XCTAssertNil(PropertyAddRows.pageLookChoice(typed: "cov", pageLooks: both, on: .mac), "a part of a name adds nothing on Return")
        XCTAssertNil(PropertyAddRows.pageLookChoice(typed: "cover", pageLooks: [.icon], on: .mac), "a note with a cover is not given another")
        XCTAssertEqual(PropertyAddRows.submittedChoice(typed: "cover", writtenNames: [], pageLooks: both), .cover(.photos), "the phone's sheet is unchanged")
    }

    func testTheVaultsIconAndCoverNamesAreListedAsTheIconAndTheCover() {
        let names = ["icon", "banner", "status"].map { name in
            PropertySuggestions.Suggestion(text: name, fileCount: 2, systemImage: "text.alignleft")
        }
        XCTAssertEqual(PropertyAddRows.vaultNames(names, pageLooks: [.icon, .cover]).map(\.text), ["status"])
        XCTAssertEqual(PropertyAddRows.vaultNames(names, pageLooks: [.cover]).map(\.text), ["icon", "status"])
    }

    func testAnAddDetailsRequestIsTakenOnceAndCanBeWithdrawn() {
        let entry = PropertyEntryRequest()
        entry.requestName(madeFrontmatter: true)
        XCTAssertEqual(entry.takeNameRequest(), PropertyEntryRequest.NameRequest(madeFrontmatter: true))
        XCTAssertNil(entry.takeNameRequest())
        entry.requestName(madeFrontmatter: false)
        entry.cancelNameRequest()
        XCTAssertNil(entry.takeNameRequest())
    }

    func testADateChipShowsTheDateShortInTheDevicesLanguage() throws {
        let britishEnglish = Locale(identifier: "en_GB")
        let zurich = try XCTUnwrap(TimeZone(identifier: "Europe/Zurich"))
        let date = try XCTUnwrap(DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: zurich, year: 2027, month: 3, day: 14, hour: 9,
                                                minute: 30).date)
        XCTAssertEqual(PropertyDateChipText.shown(date, includesTime: false, locale: britishEnglish, timeZone: zurich), "14 Mar 2027")
        // The hour's form follows the device's 12- or 24-hour setting; the day and the minutes are shown either way.
        let withTime = PropertyDateChipText.shown(date, includesTime: true, locale: britishEnglish, timeZone: zurich)
        XCTAssertTrue(withTime.hasPrefix("14 Mar 2027") && withTime.contains(":30"), withTime)
    }

    func testAPickedDateIsStoredInObsidiansFormat() throws {
        let picked = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 9, minute: 30)))
        XCTAssertEqual(PropertyDateChipText.storedValue(for: picked, includesTime: false, replacing: nil), .date("2027-03-14"))
        XCTAssertEqual(PropertyDateChipText.storedValue(for: picked, includesTime: true, replacing: nil), .dateTime("2027-03-14T09:30"))
        XCTAssertEqual(PropertyDateChipText.storedValue(for: picked, includesTime: false, replacing: "2026-01-02"), .date("2027-03-14"))
        // A date and time written with a space keeps it, and the seconds the picker does not show.
        XCTAssertEqual(PropertyDateChipText.storedValue(for: picked, includesTime: true, replacing: "2026-01-02 09:30:15"),
                       .dateTime("2027-03-14 09:30:15"))
    }

    func testARenameInThePanelsListKeepsTheValueAndRefusesTakenNames() {
        var editing = PropertyListEditing()
        let parsed = [NoteProperty(key: "status", value: .text("draft")), NoteProperty(key: "due", value: .date("2027-03-14"))]
        XCTAssertNil(editing.renaming("status", to: "Due", parsedProperties: parsed))
        XCTAssertNil(editing.renaming("status", to: " ", parsedProperties: parsed))
        XCTAssertNil(editing.renaming("status", to: "status", parsedProperties: parsed))
        XCTAssertEqual(editing.renaming("status", to: "stage", parsedProperties: parsed),
                       [NoteProperty(key: "due", value: .date("2027-03-14")), NoteProperty(key: "stage", value: .text("draft"))])
    }

    func testReadOnlyValuesShowAsText() {
        XCTAssertEqual(PropertyRow.readOnlyText(of: .text("Lisbon")), "Lisbon")
        XCTAssertEqual(PropertyRow.readOnlyText(of: .number(4)), "4")
        XCTAssertEqual(PropertyRow.readOnlyText(of: .empty), "")
        XCTAssertNil(PropertyRow.readOnlyText(of: .text("[[Packing list]]")), "a link stays a link")
        XCTAssertNil(PropertyRow.readOnlyText(of: .list(["trip"])))
        XCTAssertNil(PropertyRow.readOnlyText(of: .date("2027-03-14")))
    }

    func testEveryTypeHasItsIcon() {
        XCTAssertEqual(PropertyValueKind.allCases.map(\.systemImage), ["text.alignleft", "list.bullet", "number", "checkmark.square", "calendar", "clock"])
    }

    func testAPickedCoverIsNamedAfterItsNote() throws {
        XCTAssertEqual(WorkspaceModel.coverStem(for: try VaultPath("Trips/Lisbon.md")), "Lisbon banner")
    }
}
