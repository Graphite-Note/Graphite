/**
 * File: NoteAdditionsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: What the phone's row under a note's title offers and when it shows, how a date chip shows and stores a
 *              date, a rename in the Properties panel's own list, and the values the panel shows while read-only.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NoteAdditionsTests: XCTestCase {
    func testANoteWithoutFrontmatterOffersAllThree() {
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: ""), [.emoji, .cover, .details])
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "Some text"), [.emoji, .cover, .details])
    }

    func testOnlyWhatTheNoteLacksIsOffered() {
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "---\nicon: 🌍\n---\n"), [.cover, .details])
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "---\nbanner: \"[[beach.jpg]]\"\nbanner_y: 0.3\n---\n"), [.emoji, .details])
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "---\ntags:\n  - trip\n---\n"), [.emoji, .cover])
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "---\nicon: 🌍\nbanner: \"[[beach.jpg]]\"\ndue: 2027-03-14\n---\n"), [])
    }

    func testAnEmptyIconOrCoverIsStillOffered() {
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "---\nicon:\nbanner: \"\"\n---\n"), [.emoji, .cover, .details])
    }

    func testFrontmatterThatIsNotYAMLOffersNothing() {
        XCTAssertEqual(NoteAdditionOffer.offered(inNoteText: "---\n: : [\n---\n"), [])
    }

    func testANewOrEmptyNoteInvitesAdditions() {
        let atStart = NSRange(location: 0, length: 0)
        XCTAssertTrue(NoteAdditionOffer.invitesAdditions(noteText: "", selection: atStart, isTyping: false))
        XCTAssertTrue(NoteAdditionOffer.invitesAdditions(noteText: "---\nicon: 🌍\n---\n\n  \n", selection: atStart, isTyping: false))
    }

    func testANoteWithTextInvitesOnlyWithTheKeyboardAtItsStart() {
        let note = "---\ntitle: Trip\n---\nDay one."
        let bodyStart = ("---\ntitle: Trip\n---\n" as NSString).length
        XCTAssertFalse(NoteAdditionOffer.invitesAdditions(noteText: note, selection: NSRange(location: 0, length: 0), isTyping: false),
                       "a note opened with its cursor at the start does not")
        XCTAssertTrue(NoteAdditionOffer.invitesAdditions(noteText: note, selection: NSRange(location: bodyStart, length: 0), isTyping: true))
        XCTAssertFalse(NoteAdditionOffer.invitesAdditions(noteText: note, selection: NSRange(location: bodyStart + 3, length: 0), isTyping: true))
        XCTAssertFalse(NoteAdditionOffer.invitesAdditions(noteText: note, selection: NSRange(location: bodyStart, length: 3), isTyping: true))
    }

    func testTheOfferCacheFollowsTheFrontmatterOnly() {
        let cache = NoteAdditionOfferCache()
        XCTAssertEqual(cache.offers(inNoteText: "Text"), [.emoji, .cover, .details])
        XCTAssertEqual(cache.offers(inNoteText: "---\nicon: 🌍\n---\nText"), [.cover, .details])
        XCTAssertEqual(cache.offers(inNoteText: "---\nicon: 🌍\n---\nText typed on"), [.cover, .details])
    }

    func testTheRowSettlesOnlyWhenTheNoteHasEverything() {
        let cache = NoteAdditionOfferCache()
        _ = cache.offers(inNoteText: "---\nicon: 🌍\n---\n")
        XCTAssertFalse(cache.hasEverything)
        _ = cache.offers(inNoteText: "---\nicon: 🌍\nbanner: \"[[beach.jpg]]\"\ndue: 2027-03-14\n---\nText")
        XCTAssertTrue(cache.hasEverything)
        _ = cache.offers(inNoteText: "---\n: : [\n---\n")
        XCTAssertFalse(cache.hasEverything, "YAML that does not parse offers nothing, but the note does not have everything")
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
        XCTAssertEqual(WorkspaceModel.coverStem(for: try VaultPath("Trips/Lisbon.md")), "Lisbon cover")
    }
}
