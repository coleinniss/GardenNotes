//  Typography.swift
//  B5 Settings › Typography: the fonts and spacing notes are written in. Saved in UserDefaults ("typography")
//  and handed to every view through the environment (`\.typography`, and `\.readerSettings` for the design system).

import SwiftUI
import CaptionNotesUI

enum FontChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case rounded, sans, serif, mono
    var id: String { rawValue }

    var name: String {
        switch self {
        case .rounded: "SF Pro Rounded"
        case .sans: "SF Pro"
        case .serif: "New York"
        case .mono: "SF Mono"
        }
    }

    var design: Font.Design {
        switch self {
        case .rounded: .rounded
        case .sans: .default
        case .serif: .serif
        case .mono: .monospaced
        }
    }

    #if os(macOS)
    typealias Design = NSFontDescriptor.SystemDesign
    #else
    typealias Design = UIFontDescriptor.SystemDesign
    #endif

    var systemDesign: Design {
        switch self {
        case .rounded: .rounded
        case .sans: .default
        case .serif: .serif
        case .mono: .monospaced
        }
    }
}

struct Typography: Codable, Equatable, Sendable {
    var textFont: FontChoice = .rounded
    var headingFont: FontChoice = .rounded
    var codeFont: FontChoice = .mono
    /// Points, 14…28.
    var fontSize: Double = 17
    /// Multiples of the font size.
    var lineHeight: Double = 1.5
    /// The longest line, in em (font sizes).
    var lineWidth: Double = 48
    /// Space after a paragraph, in em.
    var paragraphSpacing: Double = 0.5
    /// First-line indent of a paragraph, in em.
    var paragraphIndent: Double = 0

    static let fontSizes: ClosedRange<Double> = 14...28
    static let lineHeights: ClosedRange<Double> = 1.2...2.2
    static let lineWidths: ClosedRange<Double> = 32...72
    static let paragraphSpacings: ClosedRange<Double> = 0...2
    static let paragraphIndents: ClosedRange<Double> = 0...4

    /// The design system's reader settings (used by ReaderText and reflowed PDFs).
    var reader: ReaderSettings {
        var r = ReaderSettings()
        r.fontSize = fontSize
        r.lineHeight = lineHeight
        r.lineWidth = lineWidth
        r.paragraphSpacing = paragraphSpacing
        r.paragraphIndent = paragraphIndent
        return r
    }

    /// Width of the note column: the line width (em × font size), never narrower than 480 pt.
    var columnWidth: CGFloat { max(480, CGFloat(lineWidth * fontSize).rounded()) }

    /// "1.5 em"
    static func em(_ v: Double) -> String { "\(v.formatted(.number.precision(.fractionLength(0...2)))) em" }
}

/// Saved as JSON in one UserDefaults string, so @AppStorage can hold it.
extension Typography: RawRepresentable {
    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8), let value = try? JSONDecoder().decode(Typography.self, from: data) else { return nil }
        self = value
    }
    var rawValue: String {
        // Sorted keys: the same settings always give the same string (RawRepresentable values compare by it).
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

extension Typography {
    enum CodingKeys: String, CodingKey {
        case textFont, headingFont, codeFont, fontSize, lineHeight, lineWidth, paragraphSpacing, paragraphIndent
    }

    // Written out: a RawRepresentable type would otherwise encode as its rawValue, which encodes itself again.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(textFont, forKey: .textFont)
        try c.encode(headingFont, forKey: .headingFont)
        try c.encode(codeFont, forKey: .codeFont)
        try c.encode(fontSize, forKey: .fontSize)
        try c.encode(lineHeight, forKey: .lineHeight)
        try c.encode(lineWidth, forKey: .lineWidth)
        try c.encode(paragraphSpacing, forKey: .paragraphSpacing)
        try c.encode(paragraphIndent, forKey: .paragraphIndent)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var t = Typography()
        t.textFont = (try? c.decodeIfPresent(FontChoice.self, forKey: .textFont)) ?? t.textFont
        t.headingFont = (try? c.decodeIfPresent(FontChoice.self, forKey: .headingFont)) ?? t.headingFont
        t.codeFont = (try? c.decodeIfPresent(FontChoice.self, forKey: .codeFont)) ?? t.codeFont
        t.fontSize = (try? c.decodeIfPresent(Double.self, forKey: .fontSize)) ?? t.fontSize
        t.lineHeight = (try? c.decodeIfPresent(Double.self, forKey: .lineHeight)) ?? t.lineHeight
        t.lineWidth = (try? c.decodeIfPresent(Double.self, forKey: .lineWidth)) ?? t.lineWidth
        t.paragraphSpacing = (try? c.decodeIfPresent(Double.self, forKey: .paragraphSpacing)) ?? t.paragraphSpacing
        t.paragraphIndent = (try? c.decodeIfPresent(Double.self, forKey: .paragraphIndent)) ?? t.paragraphIndent
        self = t
    }
}

private struct TypographyKey: EnvironmentKey { static let defaultValue = Typography() }
extension EnvironmentValues {
    var typography: Typography {
        get { self[TypographyKey.self] }
        set { self[TypographyKey.self] = newValue }
    }
}

extension View {
    /// Hands the saved typography to everything below (call once at the root of each window).
    func typography(_ t: Typography) -> some View {
        environment(\.typography, t).environment(\.readerSettings, t.reader)
    }
}
