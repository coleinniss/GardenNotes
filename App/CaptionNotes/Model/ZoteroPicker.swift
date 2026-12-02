//  ZoteroPicker.swift
//  Choosing papers in File › Import from Zotero: search by words and #tags, pick several at once.
//
//  The search box takes words and #tags together, e.g. "#methods smith 2021":
//  • A #tag keeps papers tagged with it in Zotero, or with a tag under it (#methods matches #methods/survey).
//  • Other words match the title, authors or year.
//  Every part has to match. Pure, so it's easy to test.

import Foundation

enum ZoteroPicker {
    struct Query: Equatable {
        var tags: [String] = []
        var words: [String] = []
        var isEmpty: Bool { tags.isEmpty && words.isEmpty }
    }

    static func parse(_ text: String) -> Query {
        var q = Query()
        for part in text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) {
            if part.hasPrefix("#") { if part.count > 1 { q.tags.append(part) } } else { q.words.append(part) }
        }
        return q
    }

    static func matches(_ paper: ZoteroPaper, _ query: Query) -> Bool {
        let tags = paper.tags.map { $0.lowercased() }
        let tagsMatch = query.tags.allSatisfy { want in tags.contains { $0 == want || $0.hasPrefix(want + "/") } }
        let haystack = [paper.title, paper.authors, paper.year].joined(separator: " ")
        let wordsMatch = query.words.allSatisfy { haystack.localizedCaseInsensitiveContains($0) }
        return tagsMatch && wordsMatch
    }

    static func filter(_ papers: [ZoteroPaper], _ text: String) -> [ZoteroPaper] {
        let q = parse(text)
        return q.isEmpty ? papers : papers.filter { matches($0, q) }
    }

    /// Every tag in the library, most used first (then A–Z), with how many papers have it.
    static func allTags(_ papers: [ZoteroPaper]) -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for paper in papers { for tag in Set(paper.tags.map { $0.lowercased() }) { counts[tag, default: 0] += 1 } }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
    }

    /// The search text with `tag` added, or taken out if it's already there.
    static func toggling(_ tag: String, in text: String) -> String {
        var parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if let i = parts.firstIndex(where: { $0.lowercased() == tag.lowercased() }) { parts.remove(at: i) } else { parts.append(tag) }
        return parts.joined(separator: " ") + (parts.isEmpty ? "" : " ")
    }

    /// The tags an imported paper's note gets: #zotero, its Zotero tags, then the Garden tags chosen in the
    /// import window ("Add to tags"), each once (ignoring case).
    static func noteTags(for paper: ZoteroPaper, adding extra: [String]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for tag in ["#zotero"] + paper.tags + extra where seen.insert(tag.lowercased()).inserted { out.append(tag) }
        return out
    }

    /// What's typed into "Add to tags" as a #tag ("class/bio", "#Class/Bio" → "#class/bio").
    static func gardenTag(_ typed: String) -> String? { ZoteroConvert.tag(typed) }

    /// Tags to suggest while a #tag is being typed at the end of the search ("#me" suggests #methods…).
    static func suggestions(for text: String, in papers: [ZoteroPaper], limit: Int = 6) -> [String] {
        guard let last = text.split(whereSeparator: \.isWhitespace).last, last.hasPrefix("#"),
              !text.last!.isWhitespace else { return [] }
        let typed = last.lowercased()
        return allTags(papers).map(\.tag).filter { $0.hasPrefix(typed) && $0 != typed }.prefix(limit).map { $0 }
    }
}
