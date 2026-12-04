//  CaptionText.swift
//  Text rules for captions from a model that punctuates as it listens (Nemotron):
//  - where a sentence ends, so a caption line can end there instead of at a breath;
//  - moving a second, slower pass's commas and periods onto a line without changing any of its words.

import Foundation

enum CaptionText {
    /// Words written with a period that don't end a sentence ("Dr. Patel", "e.g. this").
    static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "prof", "st", "vs", "e.g", "i.e", "fig", "vol",
                                             "approx", "dept", "u.s", "jr", "sr", "cf", "al"]
    private static let enders: Set<Character> = [".", "?", "!", "…"]
    private static let closers: Set<Character> = ["\"", "”", "’", "'", ")", "]"]

    /// Splits off the finished sentences at the front of `text`.
    /// A sentence counts as finished once the next word has started, so "3." in "3.5" or "Dr." can't end a line early.
    /// - Returns: the sentences, what's left, and how many Characters of `text` the sentences used (with the spaces after them).
    static func finishedSentences(in text: String) -> (sentences: [String], rest: String, consumed: Int) {
        let chars = Array(text)
        var sentences: [String] = []
        var start = 0
        var i = 0
        while i < chars.count {
            guard enders.contains(chars[i]) else { i += 1; continue }
            var end = i + 1 // one past the sentence's last character
            while end < chars.count, enders.contains(chars[end]) || closers.contains(chars[end]) { end += 1 }
            var next = end
            while next < chars.count, chars[next].isWhitespace { next += 1 }
            // Needs a space and then the next word.
            guard next > end, next < chars.count else { i = end; continue }
            if chars[i] == "." || chars[end - 1] == "." {
                let word = previousWord(chars, before: i)
                let following = chars[next]
                if abbreviations.contains(word) || (word.count == 1 && word.first?.isLetter == true) || following.isLowercase {
                    i = end; continue
                }
            }
            let sentence = String(chars[start..<end]).trimmingCharacters(in: .whitespaces)
            if sentence.contains(where: { $0.isLetter || $0.isNumber }) {
                sentences.append(sentence)
                start = next
            }
            i = next
        }
        return (sentences, String(chars[start...]).trimmingCharacters(in: .whitespaces), start)
    }

    /// Whether the text ends a sentence (so a pause after it can end the line).
    static func endsSentence(_ text: String) -> Bool {
        var t = Substring(text.trimmingCharacters(in: .whitespaces))
        while let last = t.last, closers.contains(last) { t = t.dropLast() }
        guard let last = t.last, enders.contains(last) else { return false }
        if last == "." {
            let word = previousWord(Array(t), before: t.count - 1)
            if abbreviations.contains(word) { return false }
        }
        return true
    }

    /// The word before position `i` without its punctuation, lowercased ("Dr" → "dr", "e.g" stays "e.g").
    private static func previousWord(_ chars: [Character], before i: Int) -> String {
        var s = i
        while s > 0, !chars[s - 1].isWhitespace { s -= 1 }
        var word = String(chars[s..<i]).lowercased()
        while let last = word.last, !(last.isLetter || last.isNumber) { word.removeLast() }
        while let first = word.first, !(first.isLetter || first.isNumber) { word.removeFirst() }
        return word
    }
}

// MARK: - Moving punctuation from a second pass

/// A line with its commas and periods taken from a second transcription. Its words never change.
struct PunctuationFix: Equatable, Sendable {
    let original: String
    let revised: String
    /// For each UTF-16 offset in `original` (0…length), where it is in `revised`; keeps word highlights on the same words.
    let offsets: [Int]

    func revisedOffset(_ old: Int) -> Int { offsets[max(0, min(old, offsets.count - 1))] }

    /// Marks the second pass may add, remove or swap. Anything else after a word (quotes, %, brackets) is left alone.
    static let marks: Set<Character> = [",", ".", "?", "!", ";", ":"]
    private static let sentenceEnds: Set<Character> = [".", "?", "!"]

    private struct Token {
        var lead: String   // before the word ("(")
        var core: String   // the word itself, as written
        var trail: String  // after it (",", ".", "”")
        var key: String    // the word for matching: lowercase letters, digits and apostrophes
    }

    /// Commas and periods from `second` for each word of `line` that both passes heard; nil if they heard different
    /// things (fewer than `minShare` of the line's words found) or nothing would change.
    /// `second` may include speech from before and after the line; only the matching stretch is used.
    static func make(line: String, second: String, minShare: Double = 0.7) -> PunctuationFix? {
        let a = tokens(line), b = tokens(second)
        guard !a.isEmpty, !b.isEmpty else { return nil }
        let pairs = align(a.map(\.key), b.map(\.key))
        guard Double(pairs.count) >= minShare * Double(a.count) else { return nil }
        let match = Dictionary(uniqueKeysWithValues: pairs)

        var out = a
        var boundaryChanged = Array(repeating: false, count: a.count) // the sentence ended/stopped ending after word i
        for (i, j) in pairs {
            guard Set(a[i].trail).isSubset(of: marks) else { continue } // keep quotes, % and the like as they are
            let theirs = String(b[j].trail.filter { marks.contains($0) })
            // The second pass's last word may be cut off mid-sentence; it says nothing about punctuation there.
            if j == b.count - 1, theirs.isEmpty { continue }
            let ended = a[i].trail.last.map(sentenceEnds.contains) ?? false
            let ends = theirs.last.map(sentenceEnds.contains) ?? false
            out[i].trail = theirs
            boundaryChanged[i] = ended != ends
        }
        // A sentence that now starts or stops mid-line takes the second pass's capital (proper nouns and "I" keep theirs).
        for i in 0..<(a.count - 1) where boundaryChanged[i] {
            guard let j = match[i + 1], let mine = out[i + 1].core.first, let theirs = b[j].core.first,
                  mine.lowercased() == theirs.lowercased(), mine != theirs,
                  String(theirs).utf16.count == String(mine).utf16.count else { continue }
            out[i + 1].core = String(theirs) + out[i + 1].core.dropFirst()
        }

        // Rebuild with the line's own spacing, mapping each old offset to its new place.
        let pieces = pieces(line)
        var revised = ""
        var offsets: [Int] = []
        var k = 0
        for piece in pieces {
            switch piece {
            case .space(let s):
                for _ in s.utf16 { offsets.append(revised.utf16.count) }
                revised += s
            case .word:
                let old = a[k], new = out[k]
                // The word and anything before it keep their length, so they map one to one.
                let base = revised.utf16.count
                for n in 0..<(old.lead + old.core).utf16.count { offsets.append(base + n) }
                revised += new.lead + new.core
                let trailStart = revised.utf16.count
                let newCount = new.trail.utf16.count
                for n in 0..<old.trail.utf16.count { offsets.append(trailStart + min(n, newCount)) }
                revised += new.trail
                k += 1
            }
        }
        offsets.append(revised.utf16.count)
        guard revised != line else { return nil }
        return PunctuationFix(original: line, revised: revised, offsets: offsets)
    }

    private enum Piece { case space(String), word(String) }

    private static func pieces(_ text: String) -> [Piece] {
        var out: [Piece] = []
        var current = ""
        var inSpace: Bool?
        for ch in text {
            let space = ch.isWhitespace
            if inSpace != nil, inSpace != space {
                out.append(inSpace! ? .space(current) : .word(current))
                current = ""
            }
            inSpace = space
            current.append(ch)
        }
        if let inSpace, !current.isEmpty { out.append(inSpace ? .space(current) : .word(current)) }
        return out
    }

    private static func tokens(_ text: String) -> [Token] {
        pieces(text).compactMap { piece in
            guard case .word(let w) = piece else { return nil }
            let chars = Array(w)
            var s = 0, e = chars.count
            while s < e, !(chars[s].isLetter || chars[s].isNumber) { s += 1 }
            while e > s, !(chars[e - 1].isLetter || chars[e - 1].isNumber) { e -= 1 }
            let core = String(chars[s..<e])
            let key = core.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" }
                .replacingOccurrences(of: "’", with: "'")
            return Token(lead: String(chars[..<s]), core: core, trail: String(chars[e...]), key: key)
        }
    }

    /// Longest common subsequence of the two word lists: pairs (index in a, index in b), in order.
    private static func align(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        let n = a.count, m = b.count
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                dp[i][j] = !a[i].isEmpty && a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0, j = 0
        while i < n, j < m {
            if !a[i].isEmpty, a[i] == b[j] { pairs.append((i, j)); i += 1; j += 1 }
            else if dp[i + 1][j] >= dp[i][j + 1] { i += 1 } else { j += 1 }
        }
        return pairs
    }
}
