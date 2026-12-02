//  Colors.swift
//  Mirrors the Figma variable collections "Primitives" and "Color" (Light / Dark).
//  Names match the Figma iOS code syntax: Figma `text/primary` → `CNColor.textPrimary`.

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Helpers

extension Color {
    /// 0xRRGGBB
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    /// A color that switches with the system appearance (light / dark).
    static func dynamic(light: Color, dark: Color) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
                ? NSColor(dark) : NSColor(light)
        })
        #endif
    }
}

// MARK: - Primitives (Figma "Primitives" collection, hidden from pickers)

public enum Palette {
    public static let neutral0   = Color(hex: 0xFFFFFF)
    public static let neutral25  = Color(hex: 0xFAF9F7)
    public static let neutral50  = Color(hex: 0xF4F3F0)
    public static let neutral100 = Color(hex: 0xECEAE6)
    public static let neutral200 = Color(hex: 0xDEDBD6)
    public static let neutral300 = Color(hex: 0xC8C4BE)
    public static let neutral400 = Color(hex: 0xA39F98)
    public static let neutral500 = Color(hex: 0x77736D)
    public static let neutral600 = Color(hex: 0x5E5A55)
    public static let neutral700 = Color(hex: 0x45423E)
    public static let neutral800 = Color(hex: 0x2E2C2A)
    public static let neutral900 = Color(hex: 0x1F1E1C)
    public static let neutral950 = Color(hex: 0x161514)

    public static let blue50  = Color(hex: 0xEEF3FC)
    public static let blue100 = Color(hex: 0xDCE6F9)
    public static let blue300 = Color(hex: 0x9DB7EA)
    public static let blue500 = Color(hex: 0x3A66C4)
    public static let blue700 = Color(hex: 0x24438A)

    public static let green50  = Color(hex: 0xECF6EF)
    public static let green300 = Color(hex: 0x9ACFAE)
    public static let green500 = Color(hex: 0x2F8A55)
    public static let green700 = Color(hex: 0x1F6640)

    public static let amber50  = Color(hex: 0xFFF6E3)
    public static let amber300 = Color(hex: 0xEBC77A)
    public static let amber500 = Color(hex: 0xB8790F)
    public static let amber700 = Color(hex: 0x8A5800)

    public static let red50  = Color(hex: 0xFCEDEC)
    public static let red300 = Color(hex: 0xEBA8A2)
    public static let red500 = Color(hex: 0xC8443A)
    public static let red700 = Color(hex: 0x9A2F27)

    public static let hlYellow = Color(hex: 0xFCE9A6)
    public static let hlPeach  = Color(hex: 0xFBD9BF)
    public static let hlGreen  = Color(hex: 0xCDEBD6)
    public static let hlBlue   = Color(hex: 0xCFE0F8)
    public static let hlPink   = Color(hex: 0xF6D3E3)
    public static let hlPurple = Color(hex: 0xE2D8F5)
}

// MARK: - Semantic tokens (Figma "Color" collection)

public enum CNColor {
    private typealias P = Palette
    private static func d(_ l: Color, _ dk: Color) -> Color { .dynamic(light: l, dark: dk) }

    // Backgrounds
    public static let bgCanvas  = d(P.neutral25,  P.neutral950)
    public static let bgSurface = d(P.neutral0,   P.neutral900)
    public static let bgSubtle  = d(P.neutral50,  P.neutral800)
    public static let bgSunken  = d(P.neutral100, P.neutral800)
    public static let bgInverse = d(P.neutral800, P.neutral50)

    // Borders
    public static let borderDefault = d(P.neutral200, P.neutral700)
    public static let borderStrong  = d(P.neutral300, P.neutral600)
    public static let borderFocus   = d(P.blue500,    P.blue300)

    // Text
    public static let textPrimary   = d(P.neutral800, P.neutral50)
    public static let textSecondary = d(P.neutral600, P.neutral300)
    public static let textTertiary  = d(P.neutral500, P.neutral400)
    public static let textOnAccent  = d(P.neutral0,   P.neutral950)
    public static let textInverse   = d(P.neutral25,  P.neutral900)

    // Accent
    public static let accentDefault = d(P.blue500, P.blue300)
    public static let accentSubtle  = d(P.blue50,  P.blue700)
    public static let accentText    = d(P.blue700, P.blue100)

    // States
    public static let successBg     = d(P.green50,  P.green700)
    public static let successBorder = d(P.green300, P.green500)
    public static let successText   = d(P.green700, P.green50)
    public static let warningBg     = d(P.amber50,  P.amber700)
    public static let warningBorder = d(P.amber300, P.amber500)
    public static let warningText   = d(P.amber700, P.amber50)
    public static let errorBg       = d(P.red50,    P.red700)
    public static let errorBorder   = d(P.red300,   P.red500)
    public static let errorText     = d(P.red700,   P.red50)
    public static let errorSolid    = d(P.red500,   P.red300)
    public static let infoBg        = d(P.blue50,   P.blue700)
    public static let infoBorder    = d(P.blue300,  P.blue500)
    public static let infoText      = d(P.blue700,  P.blue50)
}

// MARK: - Feedback state (shared by Banner, Toast, fields, etc.)

public enum CNFeedback: String, CaseIterable, Sendable {
    case info, success, warning, error

    public var background: Color {
        switch self { case .info: CNColor.infoBg; case .success: CNColor.successBg; case .warning: CNColor.warningBg; case .error: CNColor.errorBg }
    }
    public var border: Color {
        switch self { case .info: CNColor.infoBorder; case .success: CNColor.successBorder; case .warning: CNColor.warningBorder; case .error: CNColor.errorBorder }
    }
    public var foreground: Color {
        switch self { case .info: CNColor.infoText; case .success: CNColor.successText; case .warning: CNColor.warningText; case .error: CNColor.errorText }
    }
    /// SF Symbol — color is never the only signal.
    public var symbol: String {
        switch self { case .info: "info.circle"; case .success: "checkmark"; case .warning: "exclamationmark.triangle"; case .error: "xmark.circle" }
    }
}

// MARK: - Highlight colors (annotations)

public enum HighlightColor: String, CaseIterable, Identifiable, Sendable {
    case yellow, peach, green, blue, pink, purple
    public var id: String { rawValue }

    /// Highlights stay the same in light and dark: dark text sits on top of them.
    public var fill: Color {
        switch self {
        case .yellow: Palette.hlYellow; case .peach: Palette.hlPeach; case .green: Palette.hlGreen
        case .blue: Palette.hlBlue; case .pink: Palette.hlPink; case .purple: Palette.hlPurple
        }
    }
    /// Default tag mapping (editable in Settings).
    public var defaultTag: String {
        switch self {
        case .yellow: "#question"; case .peach: "#exam"; case .green: "#idea"
        case .blue: "#definition"; case .pink: "#disagree"; case .purple: "#cite"
        }
    }
    public var name: String { rawValue.capitalized }
}
