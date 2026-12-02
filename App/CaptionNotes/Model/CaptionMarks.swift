//  CaptionMarks.swift
//  Annotations on live captions, working like PDF annotations (Figma C3 and the shared six colors):
//  - highlight: a caption line (or some of its words) in a color, with a comment and tags.
//  - moment: a one-tap quick mark made while listening ("Question", "Exam"…), so you never look away to type.
//  Each color carries its tag (yellow = #question, peach = #exam…), the same mapping the PDF Reader uses.

import Foundation
import CaptionNotesUI

struct CaptionMark: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case highlight, moment }

    /// Characters within the line's text (UTF-16, like NSRange).
    struct CharRange: Codable, Hashable, Sendable {
        var location: Int
        var length: Int
        var ns: NSRange { NSRange(location: location, length: length) }
    }

    var id = UUID()
    var kind: Kind
    /// The caption line it's on (may be the line still being heard when a quick mark is made).
    var lineID: UUID
    /// When it was said (session time), for sorting and playback.
    var time: TimeInterval
    /// nil: the whole line.
    var range: CharRange?
    var colorName: String = HighlightColor.yellow.rawValue
    var comment: String = ""
    var tags: [String] = []
    var created = Date.now

    var color: HighlightColor {
        get { HighlightColor(rawValue: colorName) ?? .yellow }
        set { colorName = newValue.rawValue }
    }

    init(kind: Kind, lineID: UUID, time: TimeInterval, range: CharRange? = nil, color: HighlightColor, comment: String = "", tags: [String]? = nil) {
        self.kind = kind
        self.lineID = lineID
        self.time = time
        self.range = range
        self.colorName = color.rawValue
        self.comment = comment
        self.tags = tags ?? [color.defaultTag]
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .highlight
        lineID = try c.decode(UUID.self, forKey: .lineID)
        time = try c.decodeIfPresent(TimeInterval.self, forKey: .time) ?? 0
        range = try c.decodeIfPresent(CharRange.self, forKey: .range)
        colorName = try c.decodeIfPresent(String.self, forKey: .colorName) ?? HighlightColor.yellow.rawValue
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? .now
    }

    /// The marked words (or the whole line) from its caption.
    func text(in line: CaptionLine?) -> String {
        guard let line else { return "" }
        guard let range, range.location + range.length <= (line.text as NSString).length else { return line.text }
        return (line.text as NSString).substring(with: range.ns)
    }

    /// Keep a word range inside the line after the line was corrected.
    mutating func clamp(to text: String) {
        guard let r = range else { return }
        let n = (text as NSString).length
        if r.location >= n { range = nil; return }
        range = CharRange(location: r.location, length: min(r.length, n - r.location))
    }
}

/// The six quick marks: one per color, named after the color's tag.
enum QuickMark {
    static let all: [HighlightColor] = HighlightColor.allCases

    /// "#question" → "Question"
    static func title(_ color: HighlightColor) -> String {
        let tag = color.defaultTag.dropFirst()
        return tag.prefix(1).uppercased() + tag.dropFirst()
    }

    static func symbol(_ color: HighlightColor) -> String {
        switch color {
        case .yellow: "questionmark.circle"
        case .peach: "graduationcap"
        case .green: "lightbulb"
        case .blue: "character.book.closed"
        case .pink: "hand.thumbsdown"
        case .purple: "quote.opening"
        }
    }
}

/// Filtering marks in the sidebar (text, colors, tags), like the PDF Reader's.
struct CaptionMarkFilter: Equatable {
    var query = ""
    var colors: Set<HighlightColor> = []
    var tags: Set<String> = []
    var isActive: Bool { !query.isEmpty || !colors.isEmpty || !tags.isEmpty }

    func includes(_ mark: CaptionMark, text: String) -> Bool {
        if !colors.isEmpty, !colors.contains(mark.color) { return false }
        if !tags.isEmpty, !tags.isSubset(of: Set(mark.tags)) { return false }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let haystack = [text, mark.comment, mark.tags.joined(separator: " "), QuickMark.title(mark.color)].joined(separator: " ")
            if !haystack.localizedCaseInsensitiveContains(q) { return false }
        }
        return true
    }
}

extension Note {
    /// The caption a mark is on.
    func captionLine(_ id: UUID) -> CaptionLine? { transcript.first { $0.id == id } }

    /// Marks in the order they were said.
    var sortedMarks: [CaptionMark] { captionMarks.sorted { ($0.time, $0.created) < ($1.time, $1.created) } }

    /// Quote for the notes: "> “text”" + "> — Live, 14:02" (+ the comment).
    func quoteMarkdown(_ mark: CaptionMark) -> String {
        let line = captionLine(mark.lineID)
        var out = "> “\(mark.text(in: line))”\n> — Live, \(CaptionLine.stamp(line?.start ?? mark.time))"
        if !mark.comment.isEmpty { out += "\n" + mark.comment }
        return out
    }

    /// "“…” (Lecture 9, 14:02)"
    func citation(_ mark: CaptionMark) -> String {
        let line = captionLine(mark.lineID)
        return "“\(mark.text(in: line))” (\(displayTitle), \(CaptionLine.stamp(line?.start ?? mark.time)))"
    }
}

/// Finding text in a transcript (review mode).
enum TranscriptFind {
    struct Hit: Hashable { var lineID: UUID; var range: NSRange }

    static func hits(_ query: String, in transcript: [CaptionLine]) -> [Hit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var hits: [Hit] = []
        for line in transcript {
            let ns = line.text as NSString
            var from = 0
            while from < ns.length {
                let r = ns.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: from, length: ns.length - from))
                guard r.location != NSNotFound else { break }
                hits.append(Hit(lineID: line.id, range: r))
                from = r.location + max(1, r.length)
            }
        }
        return hits
    }
}
