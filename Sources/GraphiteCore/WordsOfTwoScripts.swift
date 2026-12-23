/**
 * File: WordsOfTwoScripts.swift
 * -----------------------------
 * Layer: Core
 * Description: The scripts written without spaces between words, and the words that hold their letters beside others, as
 *              search reads them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

extension SearchTextTokens {
    /// Letters of Chinese, Japanese, and Korean: Han ideographs, kana, bopomofo, and hangul.
    static func isChineseJapaneseOrKoreanScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF,                        // Hangul jamo
             0x2E80...0x2FDF,                        // Han radicals
             0x3005...0x3007, 0x3021...0x3029,       // ideographic iteration and number marks
             0x3031...0x3035, 0x303B...0x303C,       // kana repetition marks
             0x3040...0x30FF,                        // hiragana and katakana
             0x3100...0x312F, 0x31A0...0x31BF,       // bopomofo
             0x3130...0x318F,                        // hangul compatibility jamo
             0x31F0...0x31FF,                        // katakana phonetic extensions
             0x3400...0x4DBF, 0x4E00...0x9FFF,       // Han ideographs
             0xA960...0xA97F, 0xAC00...0xD7FF,       // hangul syllables and jamo
             0xF900...0xFAFF,                        // Han compatibility ideographs
             0xFF66...0xFFDC,                        // halfwidth katakana and hangul
             0x1B000...0x1B16F,                      // kana supplement and extensions
             0x20000...0x323AF:                      // Han ideograph extensions
            return true
        default:
            return false
        }
    }

    /// Whether a query word holding `scalar` is found anywhere inside a word rather than
    /// only at its start: letters of Chinese, Japanese and Korean, and of Thai, Lao, Myanmar
    /// and Khmer, scripts written without spaces between words (or, in Korean, with
    /// particles joined to them), where the index reads a whole run as one word. The index
    /// finds candidates for such words by the runs `literalFragments(of:)` returns.
    public static func isMatchedInsideWords(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.value >= 0x0E00 else { return false }
        if isChineseJapaneseOrKoreanScalar(scalar) || scalar.properties.isIdeographic { return true }
        switch scalar.value {
        case 0x0E00...0x0EFF, // Thai and Lao
             0x1000...0x109F, // Myanmar
             0x1780...0x17FF: // Khmer
            return true
        default:
            return false
        }
    }

    static func containsLettersMatchedInsideWords(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isMatchedInsideWords)
    }
}

/// Words that hold letters of two scripts, one of them written without spaces, for the full-text index.
public enum WordsOfTwoScripts {
    /// The words of `text` with their scripts set apart, when one of them holds letters `SearchTextTokens.isMatchedInsideWords`
    /// accepts and others; nil when none does. The index reads `我用Python写程序` as one word, so it could not find `Python` there. Each
    /// run of Chinese and the like is written `一`: it only keeps the words on both sides of it from being neighbours.
    public static func setApart(in text: String) -> String? {
        // Most text has none of these letters, which its bytes tell: from U+0E00 on they start with one of these.
        guard text.utf8.contains(where: { byte in byte >= 0xE0 && byte != 0xE2 }) else { return nil }
        var words = String.UnicodeScalarView()
        var hasWordOfBoth = false
        var previous = (isInWord: false, isMatchedInsideWords: false)
        for scalar in text.unicodeScalars {
            let isWord = scalar.isASCII ? SearchTextTokens.isASCIIWordByte(UInt8(truncatingIfNeeded: scalar.value))
                : SearchTextTokens.isWordScalar(scalar) || (previous.isInWord && SearchTextTokens.isRemovableAccent(scalar))
            guard isWord else {
                if previous.isInWord { words.append(" ") }
                previous = (false, false)
                continue
            }
            let isMatchedInside = SearchTextTokens.isMatchedInsideWords(scalar)
            if previous.isInWord, previous.isMatchedInsideWords != isMatchedInside {
                hasWordOfBoth = true
                words.append(" ")
            }
            if !isMatchedInside { words.append(scalar) } else if !previous.isInWord || !previous.isMatchedInsideWords { words.append("\u{4E00}") }
            previous = (true, isMatchedInside)
        }
        return hasWordOfBoth ? String(words) : nil
    }
}
