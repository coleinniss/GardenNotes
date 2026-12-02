//  Typography.swift
//  Mirrors the Figma text styles. SF Pro Rounded (system, design: .rounded).
//  Every style scales with Dynamic Type relative to the matching iOS text style.

import SwiftUI

public enum CNTextStyle: String, CaseIterable, Sendable {
    case display, h1, h2, h3, h4, body, bodyEmphasis, callout, captionLive, labelButton, labelSmall, footnote, meta

    /// Point size at the default Dynamic Type size (Large).
    public var size: CGFloat {
        switch self {
        case .display: 34; case .h1: 28; case .h2: 22; case .h3: 19; case .h4: 17
        case .body, .bodyEmphasis: 17; case .callout: 16; case .captionLive: 20
        case .labelButton: 17; case .labelSmall: 15; case .footnote: 13; case .meta: 12
        }
    }
    /// Line height in points (Figma). Body = 26 → 1.5 em.
    public var lineHeight: CGFloat {
        switch self {
        case .display: 42; case .h1: 36; case .h2: 30; case .h3: 28; case .h4: 26
        case .body, .bodyEmphasis: 26; case .callout: 24; case .captionLive: 32
        case .labelButton: 22; case .labelSmall: 20; case .footnote: 20; case .meta: 16
        }
    }
    public var weight: Font.Weight {
        switch self {
        case .display, .h1: .bold
        case .h2, .h3, .h4, .bodyEmphasis, .labelButton: .semibold
        case .captionLive, .labelSmall, .meta: .medium
        default: .regular
        }
    }
    /// Letter spacing as a percent of size (Figma tracking).
    public var trackingPercent: CGFloat {
        switch self {
        case .display, .h1: 0; case .h2, .h3: 0.5; case .footnote: 1.5; case .meta: 3
        default: 1
        }
    }
    public var relativeTo: Font.TextStyle {
        switch self {
        case .display: .largeTitle; case .h1: .title; case .h2: .title2; case .h3, .captionLive: .title3
        case .h4: .headline; case .body, .bodyEmphasis, .labelButton: .body; case .callout: .callout
        case .labelSmall: .subheadline; case .footnote: .footnote; case .meta: .caption
        }
    }
}

struct CNTextStyleModifier: ViewModifier {
    let style: CNTextStyle
    @ScaledMetric private var size: CGFloat
    @ScaledMetric private var lineHeight: CGFloat

    init(_ style: CNTextStyle, sizeOverride: CGFloat? = nil) {
        self.style = style
        let base = sizeOverride ?? style.size
        _size = ScaledMetric(wrappedValue: base, relativeTo: style.relativeTo)
        _lineHeight = ScaledMetric(wrappedValue: base * (style.lineHeight / style.size), relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: style.weight, design: .rounded))
            .tracking(size * style.trackingPercent / 100)
            // SF's natural line height is ≈1.19 × size; add the difference to reach the spec.
            .lineSpacing(max(0, lineHeight - size * 1.19))
    }
}

public extension View {
    /// Apply a Caption Notes text style, e.g. `.cnTextStyle(.body)`.
    func cnTextStyle(_ style: CNTextStyle, size: CGFloat? = nil) -> some View {
        modifier(CNTextStyleModifier(style, sizeOverride: size))
    }
}

// MARK: - Reader settings (Settings › Typography, B5)

/// User-adjustable reading comfort values. Line height, paragraph spacing and indent are in em.
public struct ReaderSettings: Equatable, Sendable {
    public var fontSize: CGFloat = 17          // 14…28
    public var lineHeight: CGFloat = 1.5       // 1.3…2.0
    public var lineWidth: CGFloat = 48         // em, max measure
    public var paragraphSpacing: CGFloat = 0.5 // 0…2
    public var paragraphIndent: CGFloat = 0    // 0…4
    public var captionSize: CGFloat = 20       // 16…32, independent of note text
    public init() {}

    public var maxLineWidthPoints: CGFloat { lineWidth * fontSize }
}

private struct ReaderSettingsKey: EnvironmentKey { static let defaultValue = ReaderSettings() }
public extension EnvironmentValues {
    var readerSettings: ReaderSettings {
        get { self[ReaderSettingsKey.self] }
        set { self[ReaderSettingsKey.self] = newValue }
    }
}

/// Body text that follows ReaderSettings (note editor, reflowed PDFs).
public struct ReaderText: View {
    let text: String
    @Environment(\.readerSettings) private var reader
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text)
            .font(.system(size: reader.fontSize, weight: .regular, design: .rounded))
            .tracking(reader.fontSize * 0.01)
            .lineSpacing(max(0, reader.fontSize * reader.lineHeight - reader.fontSize * 1.19))
            .padding(.leading, reader.fontSize * reader.paragraphIndent)
            .padding(.bottom, reader.fontSize * reader.paragraphSpacing)
            .frame(maxWidth: reader.maxLineWidthPoints, alignment: .leading)
            .foregroundStyle(CNColor.textPrimary)
    }
}
