//  TagTree.swift
//  The sidebar's tag tree with long groups shortened: a parent tag with many tags under it shows the first few,
//  then a "Show N more" row; opened, the whole group shows with "Show less" after it. Pure, so it's easy to test.

import Foundation

enum TagTree {
    enum Item: Hashable {
        case tag(String)
        /// "Show N more" for the tags under `parent` (lowercased) that are left out.
        case more(parent: String, hidden: Int)
        /// "Show less" after an opened group.
        case less(parent: String)
    }

    /// How many tags a group shows before "Show more".
    static let shown = 5

    /// The parent of a nested tag ("#a/b/c" → "#a/b"), lowercased; nil for a top-level tag.
    static func parent(of tag: String) -> String? {
        guard let slash = tag.range(of: "/", options: .backwards) else { return nil }
        return String(tag[..<slash.lowerBound]).lowercased()
    }

    /// `tags` (in sidebar order, a parent before what's under it) with each nested group of more than
    /// `shown + 1` tags cut to `shown`, unless the group is in `expanded`. A tag that's left out takes what's
    /// under it along. `keep` (the open tag) is never left out: its groups show whole.
    static func items(_ tags: [String], expanded: Set<String>, keep: String? = nil) -> [Item] {
        var open = expanded
        if let keep {
            var p = parent(of: keep)
            while let x = p { open.insert(x); p = parent(of: x) }
        }
        // Each group's tags (direct children only), in order.
        var groups: [String: [String]] = [:]
        for tag in tags { if let p = parent(of: tag) { groups[p, default: []].append(tag.lowercased()) } }

        var out: [Item] = []
        var hidden: [String] = []          // left-out tags; what's under them goes too
        var cut: Set<String> = []          // groups whose "Show more" is already placed
        var lessAfter: [String] = []       // opened long groups, waiting for their end
        for tag in tags {
            let t = tag.lowercased()
            // Close "Show less" for opened groups this tag is no longer inside.
            while let g = lessAfter.last, !t.hasPrefix(g + "/") { out.append(.less(parent: g)); lessAfter.removeLast() }
            if hidden.contains(where: { t.hasPrefix($0 + "/") }) { continue }
            if let p = parent(of: tag), let group = groups[p], group.count > shown + 1, !open.contains(p),
               let i = group.firstIndex(of: t), i >= shown {
                hidden.append(t)
                if cut.insert(p).inserted { out.append(.more(parent: p, hidden: group.count - shown)) }
                continue
            }
            out.append(.tag(tag))
            if let group = groups[t], group.count > shown + 1, open.contains(t), expanded.contains(t) {
                lessAfter.append(t)
            }
        }
        while let g = lessAfter.popLast() { out.append(.less(parent: g)) }
        return out
    }
}
