//  LayoutAndMotion.swift
//  Figma "Layout" and "Motion" collections + elevation effect styles.

import SwiftUI

public enum CNSpace {
    public static let s1: CGFloat = 4
    public static let s2: CGFloat = 8
    public static let s3: CGFloat = 12
    public static let s4: CGFloat = 16
    public static let s5: CGFloat = 20
    public static let s6: CGFloat = 24
    public static let s8: CGFloat = 32
    public static let s10: CGFloat = 40
    public static let s12: CGFloat = 48
    /// Minimum touch target on every platform.
    public static let minTarget: CGFloat = 44
}

public enum CNRadius {
    public static let sm: CGFloat = 6
    public static let md: CGFloat = 10
    public static let lg: CGFloat = 14
    public static let xl: CGFloat = 20
}

public enum CNElevation {
    case resting, floating
}

public extension View {
    /// Figma effect styles "Elevation/1 · Resting" and "Elevation/2 · Floating".
    @ViewBuilder func cnElevation(_ level: CNElevation) -> some View {
        switch level {
        case .resting:
            self.shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
                .shadow(color: .black.opacity(0.05), radius: 6, y: 4)
        case .floating:
            self.shadow(color: .black.opacity(0.10), radius: 12, y: 8)
                .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
        }
    }

    /// Standard card: surface fill, 1pt border, radius lg.
    func cnCard(radius: CGFloat = CNRadius.lg, border: Color = CNColor.borderDefault, lineWidth: CGFloat = 1, fill: Color = CNColor.bgSurface) -> some View {
        self.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(border, lineWidth: lineWidth))
    }
}

/// Motion tokens (ms in Figma). All animations go through `CNMotion` so Reduce Motion is respected.
public enum CNMotion {
    public static let instant: Double = 0.10
    public static let fast: Double = 0.15
    public static let base: Double = 0.20
    public static let slow: Double = 0.28
    public static let deliberate: Double = 0.35
    public static let toastHold: Double = 4
    public static let undoHold: Double = 6

    public static func standard(_ d: Double = base) -> Animation { .easeOut(duration: d) }
    public static func emphasized(_ d: Double = slow) -> Animation { .timingCurve(0.4, 0, 0.2, 1, duration: d) }
    public static let spring: Animation = .spring(response: 0.35, dampingFraction: 0.85)
}

public extension View {
    /// Animates with `animation`, or crossfades quickly when Reduce Motion is on.
    func cnAnimation<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(ReduceMotionAnimation(animation: animation, value: value))
    }
}

private struct ReduceMotionAnimation<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.animation(reduceMotion ? .linear(duration: CNMotion.fast) : animation, value: value)
    }
}
