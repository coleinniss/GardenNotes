//  Codebook.swift
//  The codes you tag caption highlights with in a live session (the live redesign, Nov 29).
//  A code is a name, the #tag it files under, and a highlight color. A codebook is a named set of codes:
//  "Six colors" (the colors' own tags: #question, #exam…) is the default preset; your own presets come later
//  (redesign step 5: the codebook editor).

import Foundation
import CaptionNotesUI

struct Code: Identifiable, Hashable, Codable, Sendable {
    var name: String
    /// "#question": what a coded highlight is tagged with, and so where it files across Garden.
    var tag: String
    var colorName: String
    /// SF Symbol shown with the code in the notes (inside its #tag chip).
    var symbol: String = "tag.fill"

    var id: String { tag }
    var color: HighlightColor { HighlightColor(rawValue: colorName) ?? .yellow }

    init(name: String, tag: String, color: HighlightColor, symbol: String = "tag.fill") {
        self.name = name
        self.tag = tag.hasPrefix("#") ? tag : "#" + tag
        self.colorName = color.rawValue
        self.symbol = symbol
    }
}

struct Codebook: Identifiable, Hashable, Codable, Sendable {
    var name: String
    var codes: [Code]
    var id: String { name }

    /// The default preset: one code per highlight color, named after the color's tag (Question, Exam, Idea…).
    static let sixColors = Codebook(
        name: "Six colors",
        codes: HighlightColor.allCases.map {
            Code(name: QuickMark.title($0), tag: $0.defaultTag, color: $0, symbol: QuickMark.symbol($0))
        })

    /// The code a #tag belongs to (ignoring case), for drawing coded quotes in the notes. Your presets come
    /// first, so a code you recolored draws in your color.
    static func code(forTag tag: String) -> Code? {
        known.reversed().first { $0.tag.caseInsensitiveCompare(tag) == .orderedSame }
    }
}

// MARK: - Your codebooks (redesign step 5)

/// Every codebook you have: "Six colors" (built in, can't be edited or deleted) plus your own presets,
/// and which one the live toolbar shows. Saved as JSON in UserDefaults ("codebooks").
struct CodebookLibrary: Codable, Hashable, Sendable {
    var custom: [Codebook] = []
    var selectedName: String = Codebook.sixColors.name

    var all: [Codebook] { [Codebook.sixColors] + custom }
    var selected: Codebook { all.first { $0.name == selectedName } ?? .sixColors }

    static func isBuiltIn(_ book: Codebook) -> Bool { book.name == Codebook.sixColors.name }

    /// A new preset, starting from a copy of `base`, with a name not taken yet. It becomes the selected one.
    @discardableResult
    mutating func addPreset(named name: String = "My codes", from base: Codebook = .sixColors) -> Codebook {
        let book = Codebook(name: uniqueName(name), codes: base.codes)
        custom.append(book)
        selectedName = book.name
        return book
    }

    mutating func deletePreset(_ name: String) {
        custom.removeAll { $0.name == name }
        if selectedName == name { selectedName = Codebook.sixColors.name }
    }

    /// Rename a preset (ignored for the built-in one, a blank name, or a name already taken).
    mutating func renamePreset(_ name: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !all.contains(where: { $0.name == trimmed }),
              let i = custom.firstIndex(where: { $0.name == name }) else { return }
        custom[i].name = trimmed
        if selectedName == name { selectedName = trimmed }
    }

    /// Change a preset's codes (ignored for the built-in one).
    mutating func updateCodes(of name: String, _ change: (inout [Code]) -> Void) {
        guard let i = custom.firstIndex(where: { $0.name == name }) else { return }
        change(&custom[i].codes)
    }

    /// A code whose tag isn't in the preset yet ("#code", "#code-2"…), in the next unused color.
    static func newCode(in codes: [Code]) -> Code {
        var n = 1, tag = "#code"
        while codes.contains(where: { $0.tag.caseInsensitiveCompare(tag) == .orderedSame }) { n += 1; tag = "#code-\(n)" }
        let used = Set(codes.map(\.colorName))
        let color = HighlightColor.allCases.first { !used.contains($0.rawValue) } ?? HighlightColor.allCases[codes.count % 6]
        return Code(name: n == 1 ? "Code" : "Code \(n)", tag: tag, color: color)
    }

    private func uniqueName(_ name: String) -> String {
        var candidate = name, n = 2
        while all.contains(where: { $0.name == candidate }) { candidate = "\(name) \(n)"; n += 1 }
        return candidate
    }

    // Saving

    static let defaultsKey = "codebooks"

    static func load(_ defaults: UserDefaults = .standard) -> CodebookLibrary {
        guard !DemoMode.isOn, let data = defaults.data(forKey: defaultsKey),
              let library = try? JSONDecoder().decode(CodebookLibrary.self, from: data) else { return CodebookLibrary() }
        return library
    }

    func save(_ defaults: UserDefaults = .standard) {
        if !DemoMode.isOn, let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
        Codebook.known = all.flatMap(\.codes)
    }
}

extension Codebook {
    /// Every code in every codebook, for drawing coded quotes in the notes (kept up to date by `save`).
    nonisolated(unsafe) static var known: [Code] = CodebookLibrary.load().all.flatMap(\.codes)
}
