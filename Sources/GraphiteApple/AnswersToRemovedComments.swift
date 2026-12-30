/**
 * File: AnswersToRemovedComments.swift
 * ------------------------------------
 * Layer: Apple
 * Description: The answers in a PDF that name a comment no page has any more, without that name, or with the name of the
 *              comment that took its place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation

/// Answers (`/IRT`, "in reply to") whose comment was deleted or made anew.
///
/// PDFKit leaves an answer as it is when its comment is taken off the page, and so writes the deleted comment too, which
/// the answer still leads to. The standard has both on the same page (ISO 32000-2, 12.5.6.2). An answer whose comment is
/// gone is a comment of its own, with all its text, as after a page change (`PDFCarriedAnnotationEntries`). A comment that
/// was changed is a new annotation of the same name, which its answers then name.
/// In an encrypted file, where equal names have other bytes in each object, the new one is not found: its answers then name none.
enum AnswersToRemovedComments {
    struct Answer {
        let bytes: Data
        /// What the answer still refers to.
        let references: [Int]
    }

    /// How an answer names its comment, and whether it is an answer or part of a group, which means nothing without one.
    private static let answerKeys = ["IRT", "RT"]
    /// Apple's own copy of an annotation.
    private static let applesCopyKey = "AAPL:AKExtras"

    /// The answers that change, by object number.
    /// - Parameter pageNumbersByAnnotation: The page of each object a page names as its annotation.
    static func find(among answerNumbers: [Int], pageNumbersByAnnotation: [Int: Int], currentBytes: (Int) -> Data?) -> [Int: Answer] {
        var answers: [Int: Answer] = [:]
        for number in answerNumbers {
            guard let pageNumber = pageNumbersByAnnotation[number], var answer = currentBytes(number).flatMap(EditedObject.init(bytes:)),
                  case .reference(let commentNumber)? = answer.dictionary.entries["IRT"], pageNumbersByAnnotation[commentNumber] == nil else { continue }
            let successor = successor(ofComment: commentNumber, answeredBy: number, currentBytes: currentBytes,
                                      annotationsOfPage: { pageNumbersByAnnotation.filter { _, page in page == pageNumber }.keys.sorted() })
            if let successor {
                answer.setEntry("IRT", to: "\(successor) 0 R")
            } else {
                for key in answerKeys { answer.removeEntry(key) }
            }
            for key in answerKeys { answer.removeEntry(key, inDictionariesUnder: applesCopyKey) }
            var references: [Int] = []
            PDFSyntaxValue.dictionary(answer.dictionary).collectReferences(into: &references)
            answers[number] = Answer(bytes: answer.bytes, references: references)
        }
        return answers
    }

    /// The annotation of the page with the comment's name; nil when it has none or the page has no other of it.
    private static func successor(ofComment commentNumber: Int, answeredBy answerNumber: Int, currentBytes: (Int) -> Data?,
                                  annotationsOfPage: () -> [Int]) -> Int? {
        func name(of number: Int) -> Data? {
            guard case .string(let name)? = currentBytes(number).flatMap(EditedObject.init(bytes:))?.dictionary.entries["NM"], !name.isEmpty else { return nil }
            return name
        }
        guard let commentName = name(of: commentNumber) else { return nil }
        return annotationsOfPage().first { number in number != answerNumber && name(of: number) == commentName }
    }
}
