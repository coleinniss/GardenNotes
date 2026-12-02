//  Buttons.swift
//  Figma: Button · Sign-in Button · Toolbar Button

import SwiftUI

// MARK: - Button

public struct CNButton: View {
    public enum Style: String, CaseIterable, Sendable { case primary, secondary, tertiary, destructive }

    let title: String
    let style: Style
    let isLoading: Bool
    let loadingTitle: String
    let action: () -> Void

    public init(_ title: String, style: Style = .primary, isLoading: Bool = false,
                loadingTitle: String = "Saving…", action: @escaping () -> Void) {
        self.title = title; self.style = style; self.isLoading = isLoading
        self.loadingTitle = loadingTitle; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: CNSpace.s2) {
                if isLoading { ProgressView().controlSize(.small) }
                Text(isLoading ? loadingTitle : title).cnTextStyle(.labelButton)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(CNButtonStyle(style: style))
        .disabled(isLoading)
        .accessibilityLabel(isLoading ? loadingTitle : title)
    }
}

public struct CNButtonStyle: ButtonStyle {
    let style: CNButton.Style
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(style: CNButton.Style) { self.style = style }

    public func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .padding(.horizontal, CNSpace.s5)
            .frame(minHeight: CNSpace.minTarget)
            .foregroundStyle(foreground)
            .tint(foreground)
            .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(background(pressed)))
            .overlay {
                if style == .secondary && isEnabled {
                    RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).strokeBorder(CNColor.borderStrong)
                }
            }
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: CNMotion.instant), value: pressed)
    }

    private var foreground: Color {
        guard isEnabled else { return CNColor.textTertiary }
        switch style {
        case .primary, .destructive: return CNColor.textOnAccent
        case .secondary: return CNColor.textPrimary
        case .tertiary: return CNColor.accentText
        }
    }
    private func background(_ pressed: Bool) -> Color {
        guard isEnabled else { return CNColor.bgSunken }
        switch style {
        case .primary: return pressed ? CNColor.accentText : CNColor.accentDefault
        case .secondary: return pressed ? CNColor.bgSunken : CNColor.bgSurface
        case .tertiary: return pressed ? CNColor.accentSubtle : .clear
        case .destructive: return pressed ? CNColor.errorText : CNColor.errorSolid
        }
    }
}

// MARK: - Sign-in button

public struct SignInButton: View {
    public enum Provider: String, CaseIterable, Sendable { case apple, google, email }
    public enum State: String, CaseIterable, Sendable { case normal, loading, error }

    let provider: Provider
    let state: State
    let action: () -> Void

    public init(_ provider: Provider, state: State = .normal, action: @escaping () -> Void) {
        self.provider = provider; self.state = state; self.action = action
    }

    private var title: String {
        switch state {
        case .loading: "Connecting…"
        case .error: "Try again"
        case .normal:
            switch provider { case .apple: "Continue with Apple"; case .google: "Continue with Google"; case .email: "Continue with email" }
        }
    }
    private var fg: Color { provider == .apple ? CNColor.textInverse : CNColor.textPrimary }
    private var bg: Color {
        switch provider { case .apple: CNColor.bgInverse; case .google: CNColor.bgSurface; case .email: CNColor.bgSubtle }
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if state == .loading { ProgressView().controlSize(.small).tint(fg) }
                else {
                    switch provider {
                    // NOTE: production must use the official Apple / Google logo assets
                    // (SignInWithAppleButton and Google's branding guidelines).
                    case .apple: Image(systemName: "apple.logo")
                    case .google: Image(systemName: "g.circle")
                    case .email: Image(systemName: "envelope")
                    }
                }
                Text(title).cnTextStyle(.labelButton)
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(bg))
            .overlay(
                RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous)
                    .strokeBorder(state == .error ? CNColor.errorBorder : (provider == .google ? CNColor.borderStrong : .clear),
                                  lineWidth: state == .error ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(state == .loading)
    }
}

// MARK: - Toolbar button

public struct ToolbarButton<Label: View>: View {
    let isActive: Bool
    let accessibilityName: String
    let action: () -> Void
    let label: Label

    public init(_ accessibilityName: String, isActive: Bool = false, action: @escaping () -> Void,
                @ViewBuilder label: () -> Label) {
        self.accessibilityName = accessibilityName; self.isActive = isActive; self.action = action; self.label = label()
    }

    public var body: some View {
        Button(action: action) { label }
            .buttonStyle(ToolbarButtonStyle(isActive: isActive))
            .accessibilityLabel(accessibilityName)
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

public extension ToolbarButton where Label == AnyView {
    /// Text glyph (H1, B, #, [[) or SF Symbol name.
    init(_ accessibilityName: String, glyph: String? = nil, symbol: String? = nil, isActive: Bool = false, action: @escaping () -> Void) {
        let view: AnyView = if let symbol {
            AnyView(Image(systemName: symbol).font(.system(size: 18, weight: .medium)))
        } else {
            AnyView(Text(glyph ?? "").cnTextStyle(.h4))
        }
        self.init(accessibilityName, isActive: isActive, action: action) { view }
    }
}

struct ToolbarButtonStyle: ButtonStyle {
    let isActive: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(!isEnabled ? CNColor.textTertiary : (isActive ? CNColor.accentText : CNColor.textPrimary))
            .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
            .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                .fill(configuration.isPressed ? CNColor.bgSunken : (isActive ? CNColor.accentSubtle : .clear)))
            .animation(.easeOut(duration: CNMotion.instant), value: configuration.isPressed)
    }
}

/// The floating format toolbar (iPad + Mac) / keyboard accessory bar (iPhone).
public struct FormatToolbar: View {
    @Binding var activeHeading: Int?
    var onTool: (String) -> Void
    var onCaptions: () -> Void
    var onHide: () -> Void

    public init(activeHeading: Binding<Int?>, onTool: @escaping (String) -> Void,
                onCaptions: @escaping () -> Void, onHide: @escaping () -> Void) {
        _activeHeading = activeHeading; self.onTool = onTool; self.onCaptions = onCaptions; self.onHide = onHide
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { level in
                ToolbarButton("Heading \(level)", glyph: "H\(level)", isActive: activeHeading == level) {
                    activeHeading = activeHeading == level ? nil : level
                }
            }
            Divider().frame(height: 24)
            ToolbarButton("Bold", glyph: "B") { onTool("bold") }
            ToolbarButton("Italic", symbol: "italic") { onTool("italic") }
            ToolbarButton("Add tag", glyph: "#") { onTool("tag") }
            ToolbarButton("Link a note", glyph: "[[") { onTool("link") }
            ToolbarButton("Checkbox", symbol: "checkmark.square") { onTool("todo") }
            ToolbarButton("Table", symbol: "tablecells") { onTool("table") }
            ToolbarButton("Image", symbol: "photo") { onTool("image") }
            Divider().frame(height: 24)
            Button(action: onCaptions) {
                Label("Captions", systemImage: "mic.fill").cnTextStyle(.labelSmall)
                    .foregroundStyle(CNColor.textOnAccent)
                    .padding(.horizontal, CNSpace.s3).frame(minHeight: CNSpace.minTarget)
                    .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.errorSolid))
            }.buttonStyle(.plain)
            ToolbarButton("Hide toolbar", symbol: "chevron.down") { onHide() }
        }
        .padding(6)
        .cnCard(radius: CNRadius.lg)
        .cnElevation(.floating)
    }
}
