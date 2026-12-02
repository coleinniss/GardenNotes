//  Garden.swift
//  The knowledge garden, seen from above: one round garden.
//
//  • Each top-level tag is a bed: a wedge of the circle, sized by the passages filed anywhere under it
//    (small beds get a minimum share so they stay tappable).
//  • Each tag with passages of its own is a plant. Distance from the center is depth:
//    ring 0 holds a bed's own tag (#exam), ring 1 #bed/tag, ring 2 #bed/tag/subtag, ring 3 anything deeper.
//  • A tag gets a slice of its parent's slice, sized by everything filed under it, so a branch reads outward.
//
//  A garden can also be grown for one tag group (`within: "#class"`): only #class and the tags under it are
//  planted, and #class's own tags become the beds (#class/bio, #class/stats), with #class's own passages as a
//  bed of their own. Rings then count from the group (#class/bio is ring 0, #class/bio/cells ring 1).
//
//  Angles are radians in screen coordinates (0 = right, increasing clockwise); beds start at the top.
//  Pure, so it's easy to test.

import Foundation

struct GardenPlant: Identifiable, Hashable, Sendable {
    var tag: String
    /// 0 for "#exam", 1 for "#class/bio", …
    var depth: Int
    /// Passages filed under exactly this tag (not its nested tags).
    var passages: Int
    /// When a note holding one of those passages was last changed.
    var lastAdded: Date?
    var angle: Double
    var ring: Int
    /// The tag's synthesis has your own words in it: the plant flowers.
    var hasSynthesis = false

    var id: String { tag.lowercased() }
    /// "#class/bio" → "bio"
    var name: String { TagParser.leafName(tag) }

    /// Not added to in this many days: the plant fades.
    static let fadeAfterDays = 14
    func isFaded(now: Date = .now) -> Bool {
        guard let lastAdded else { return true }
        return now.timeIntervalSince(lastAdded) > Double(Self.fadeAfterDays) * 86_400
    }
}

struct GardenBed: Identifiable, Hashable, Sendable {
    var tag: String
    /// Passages filed anywhere under this tag.
    var passages: Int
    var startAngle: Double
    var endAngle: Double
    var plants: [GardenPlant]

    var id: String { tag.lowercased() }
    var midAngle: Double { (startAngle + endAngle) / 2 }
}

struct Garden: Sendable {
    var beds: [GardenBed]
    var totalPassages: Int
    /// How many rings are in use (1…4).
    var ringCount: Int

    var plants: [GardenPlant] { beds.flatMap(\.plants) }
    var isEmpty: Bool { beds.isEmpty }

    static let maxRings = 4
    /// Every bed gets at least this share of the circle.
    static let minBedShare = 0.08

    /// The tag group this garden is narrowed to ("#class"), or nil for every tag.
    var scope: String?

    init(notes: [Note], within scope: String? = nil) {
        let scopeKey = scope?.lowercased()
        self.scope = scope
        // Count passages per tag. A passage with two tags counts once for each.
        var own: [String: Int] = [:]
        var display: [String: String] = [:]
        var last: [String: Date] = [:]
        for note in notes where note.trashed == nil {
            for passage in PassageParser.passages(in: note) {
                for tag in passage.tags {
                    if let scope, !TagParser.tag(tag, isWithin: scope) { continue }
                    let key = tag.lowercased()
                    own[key, default: 0] += 1
                    if display[key] == nil { display[key] = tag }
                    last[key] = max(last[key] ?? .distantPast, note.modified)
                }
            }
        }

        let synthesized = Set(notes.lazy.filter { $0.trashed == nil && Synthesis.hasOwnWords($0) }
            .compactMap { $0.synthesisOf?.lowercased() })

        // Every tag with passages, plus the parents it implies (#class for #class/bio).
        var keys = Set<String>()
        for key in own.keys {
            let parts = key.dropFirst().split(separator: "/")
            // In a tag group, the parents above the group's own tag aren't planted.
            let first = scopeKey.map { $0.filter { $0 == "/" }.count } ?? 0
            for i in parts.indices where i >= first {
                let k = "#" + parts[...i].joined(separator: "/")
                keys.insert(k)
                if display[k] == nil {
                    // A parent shown with the spelling of the first tag that implies it.
                    let source = display[key] ?? key
                    display[k] = String(source.prefix(k.count))
                }
            }
        }
        let scopeDepth = scopeKey.map { $0.filter { $0 == "/" }.count } ?? -1
        /// The tag one level up, or nil for a bed. In a tag group, the group and its own tags are beds.
        func parent(_ k: String) -> String? {
            guard k.contains("/"), k != scopeKey else { return nil }
            let p = String(k[..<k.lastIndex(of: "/")!])
            return p == scopeKey ? nil : p
        }
        /// Ring depth: from the top in the whole garden, from the group's own tags in a tag group.
        func depth(_ k: String) -> Int {
            guard scopeKey != nil else { return k.filter { $0 == "/" }.count }
            return max(k.filter { $0 == "/" }.count - scopeDepth - 1, 0)
        }
        var subtree: [String: Int] = [:]
        for key in keys {
            var k: String? = key
            while let current = k { subtree[current, default: 0] += own[key] ?? 0; k = parent(current) }
        }
        // In a tag group the group's own tag is only a bed for its own passages, not a parent of the others.
        if let scopeKey, keys.contains(scopeKey) {
            if (own[scopeKey] ?? 0) > 0 { subtree[scopeKey] = own[scopeKey] } else { keys.remove(scopeKey) }
        }
        var children: [String: [String]] = [:]
        for key in keys { if let p = parent(key) { children[p, default: []].append(key) } }
        for k in children.keys { children[k]!.sort { display[$0]!.localizedStandardCompare(display[$1]!) == .orderedAscending } }

        let tops = keys.filter { parent($0) == nil }.sorted {
            subtree[$0]! != subtree[$1]! ? subtree[$0]! > subtree[$1]! : $0 < $1
        }
        let total = own.values.reduce(0, +)
        let weights = tops.map { max(Double(subtree[$0]!), Double(total) * Self.minBedShare) }
        let weightSum = weights.reduce(0, +)

        var beds: [GardenBed] = []
        var maxDepth = 0
        var start = -Double.pi / 2
        for (i, top) in tops.enumerated() {
            let end = start + weights[i] / weightSum * 2 * .pi
            var plants: [GardenPlant] = []
            func plant(_ k: String, at angle: Double) {
                guard let n = own[k], n > 0 else { return }
                let d = depth(k)
                maxDepth = max(maxDepth, d)
                plants.append(GardenPlant(tag: display[k]!, depth: d, passages: n, lastAdded: last[k],
                                          angle: angle, ring: min(d, Self.maxRings - 1), hasSynthesis: synthesized.contains(k)))
            }
            func place(under p: String, from s: Double, to e: Double) {
                let kids = children[p] ?? []
                let kidsTotal = Double(kids.reduce(0) { $0 + subtree[$1]! })
                guard kidsTotal > 0 else { return }
                var a = s
                for kid in kids {
                    let b = a + (e - s) * Double(subtree[kid]!) / kidsTotal
                    plant(kid, at: (a + b) / 2)
                    place(under: kid, from: a, to: b)
                    a = b
                }
            }
            plant(top, at: (start + end) / 2)
            place(under: top, from: start, to: end)
            beds.append(GardenBed(tag: display[top]!, passages: subtree[top]!, startAngle: start, endAngle: end, plants: plants))
            start = end
        }
        self.beds = beds
        self.totalPassages = total
        self.ringCount = beds.isEmpty ? 0 : min(maxDepth + 1, Self.maxRings)
    }
}

extension NoteStore {
    var garden: Garden { Garden(notes: notes) }
}
