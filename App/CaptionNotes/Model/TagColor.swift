//  TagColor.swift
//  Optional color for a tag. Nested tags inherit their parent's color unless they have their own.
//  Color is never the only cue: tags always show their name too.

import SwiftUI
import CaptionNotesUI

enum TagColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case red, orange, yellow, green, teal, blue, purple, pink, gray

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .red: Palette.red500
        case .orange: Color(red: 0.86, green: 0.45, blue: 0.13)
        case .yellow: Palette.amber500
        case .green: Palette.green500
        case .teal: Color(red: 0.13, green: 0.55, blue: 0.56)
        case .blue: Palette.blue500
        case .purple: Color(red: 0.49, green: 0.36, blue: 0.78)
        case .pink: Color(red: 0.80, green: 0.30, blue: 0.55)
        case .gray: Palette.neutral500
        }
    }
}
