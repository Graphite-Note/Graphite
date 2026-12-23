/**
 * File: SearchSuggestionPlanTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: What the iPhone's search field offers: recent searches before anything is typed, the operators one tap away,
 *              and what a search that found nothing suggests.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class SearchSuggestionPlanTests: XCTestCase {
    private let searches = RecentSearches(queries: ["tag:#travel", "budget plan", "packing"])

    func testBeforeAnythingIsTypedThePhoneListsRecentSearchesAndKeepsTheOperatorsBehindOneRow() {
        let closed = SearchSuggestionPlan(query: "", recentSearches: searches, usesPhoneLayout: true, isOperatorListOpen: false)
        XCTAssertEqual(closed.recentSearches, ["tag:#travel", "budget plan", "packing"])
        XCTAssertTrue(closed.offersOperatorList)
        XCTAssertTrue(closed.operators.isEmpty, "Not eleven operators at once.")
        let open = SearchSuggestionPlan(query: "", recentSearches: searches, usesPhoneLayout: true, isOperatorListOpen: true)
        XCTAssertEqual(open.operators, SearchOperatorSuggestion.all)
    }

    func testWhileAWordIsTypedNoSuggestionCoversTheResults() {
        let typing = SearchSuggestionPlan(query: "pack", recentSearches: searches, usesPhoneLayout: true, isOperatorListOpen: true)
        XCTAssertTrue(typing.recentSearches.isEmpty)
        XCTAssertFalse(typing.offersOperatorList)
        XCTAssertTrue(typing.operators.isEmpty)
    }

    func testAfterASpaceTheOperatorsCanBeOpenedButNoRecentSearchIsOffered() {
        let afterSpace = SearchSuggestionPlan(query: "budget ", recentSearches: searches, usesPhoneLayout: true, isOperatorListOpen: false)
        XCTAssertTrue(afterSpace.recentSearches.isEmpty)
        XCTAssertTrue(afterSpace.offersOperatorList)
    }

    func testOnTheIPadAndTheMacTheOperatorsStayAsTheyWere() {
        let wide = SearchSuggestionPlan(query: "", recentSearches: searches, usesPhoneLayout: false, isOperatorListOpen: false)
        XCTAssertEqual(wide.operators, SearchOperatorSuggestion.all)
        XCTAssertTrue(wide.recentSearches.isEmpty)
        XCTAssertFalse(wide.offersOperatorList)
        XCTAssertTrue(SearchSuggestionPlan(query: "pack", recentSearches: searches, usesPhoneLayout: false, isOperatorListOpen: false).operators.isEmpty)
    }

    func testOperatorTermsAreToldFromWords() {
        for term in ["tag:#travel", "path:Trips", "-file:draft", "task-todo:", "[status:draft]", "Folder:Work"] {
            XCTAssertTrue(SearchNoResultsAdvice.isOperatorTerm(term), term)
        }
        for term in ["packing", "tagline", "to:do", "-hyphen"] {
            XCTAssertFalse(SearchNoResultsAdvice.isOperatorTerm(term), term)
        }
    }

    func testANoResultsSearchSuggestsTheQueryWithoutItsOperatorsAndWithoutItsLastWord() {
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget tag:#travel"), ["budget"])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "lisbon hotel budget"), ["lisbon hotel"])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "lisbon tag:#travel path:Trips"), ["lisbon", "lisbon tag:#travel"])
        XCTAssertTrue(SearchNoResultsAdvice.widerQueries(for: "lisbon").isEmpty, "One word has nothing wider.")
        XCTAssertTrue(SearchNoResultsAdvice.widerQueries(for: "tag:#travel").isEmpty)
    }

    /// Words in quotes, a property's brackets and a group stay whole, so what is offered is a search as the person wrote it.
    func testAWiderSearchNeverCutsAPhraseAPropertyOrAGroup() {
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "path:\"My Folder\" budget"), ["budget", "path:\"My Folder\""])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget \"exact phrase\""), ["budget"])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget “exact phrase”"), ["budget"], "The keyboard's curly quotes hold a phrase too.")
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget [due date:next week]"), ["budget"])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget -(paris rome)"), ["budget"])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget /pa ris/"), ["budget"])
        XCTAssertEqual(SearchNoResultsAdvice.widerQueries(for: "budget path: Trips"), ["budget"])
        XCTAssertTrue(SearchNoResultsAdvice.widerQueries(for: "lisbon OR rome").isEmpty, "One of two is not wider than either.")
        XCTAssertTrue(SearchNoResultsAdvice.tips(for: "\"the path: home\"").first?.contains("spelling") == true)
    }

    func testTheTipsPointToTheOperatorsOrToTheSpellingAndToFilteringByName() {
        XCTAssertTrue(SearchNoResultsAdvice.tips(for: "budget tag:#x").first?.contains("operator") == true)
        XCTAssertTrue(SearchNoResultsAdvice.tips(for: "budget").first?.contains("spelling") == true)
        XCTAssertTrue(SearchNoResultsAdvice.tips(for: "budget").last?.contains("Names and the text") == true)
    }
}
