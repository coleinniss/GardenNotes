//  Inputs.swift
//  Figma: Text Field · Checkbox Row · Segmented Control · Color Swatch · Tag Chip

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Text field

public struct CNTextField: View {
    public enum Validation: Equatable, Sendable { case none, error(String), success(String) }

    let label: String
    let placeholder: String
    @Binding var text: String
    let helper: String?
    let validation: Validation
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled

    public init(_ label: String, text: Binding<String>, placeholder: String = "", helper: String? = nil, validation: Validation = .none) {
        self.label = label; _text = text; self.placeholder = placeholder; self.helper = helper; self.validation = validation
    }

    private var borderColor: Color {
        switch validation {
        case .error: return CNColor.errorBorder
        case .success: return CNColor.successBorder
        case .none: return focused ? CNColor.borderFocus : CNColor.borderDefault
        }
    }
    private var borderWidth: CGFloat { (focused || validation != .none) ? 2 : 1 }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).cnTextStyle(.labelSmall).foregroundStyle(CNColor.textSecondary)
            TextField(placeholder, text: $text)
                .cnTextStyle(.body)
                .foregroundStyle(isEnabled ? CNColor.textPrimary : CNColor.textTertiary)
                .focused($focused)
                .padding(.horizontal, CNSpace.s4)
                .frame(minHeight: 50)
                .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                    .fill(!isEnabled ? CNColor.bgSunken : (validation.isError ? CNColor.errorBg : CNColor.bgSurface)))
                .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).strokeBorder(borderColor, lineWidth: borderWidth))
                .cnAnimation(.easeOut(duration: CNMotion.fast), value: focused)
            helperView
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var helperView: some View {
        switch validation {
        case .error(let msg):
            Label(msg, systemImage: CNFeedback.error.symbol).cnTextStyle(.footnote).foregroundStyle(CNColor.errorText)
                .accessibilityLabel("Error: \(msg)")
        case .success(let msg):
            Label(msg, systemImage: CNFeedback.success.symbol).cnTextStyle(.footnote).foregroundStyle(CNColor.successText)
        case .none:
            if let helper { Text(helper).cnTextStyle(.footnote).foregroundStyle(isEnabled ? CNColor.textSecondary : CNColor.textTertiary) }
        }
    }
}

private extension CNTextField.Validation { var isError: Bool { if case .error = self { return true }; return false } }

// MARK: - Checkbox row

public struct CheckboxRow: View {
    let label: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    public init(_ label: String, isOn: Binding<Bool>) { self.label = label; _isOn = isOn }

    public var body: some View {
        Button {
            withAnimation(CNMotion.spring) { isOn.toggle() }
            #if os(iOS)
            UISelectionFeedbackGenerator().selectionChanged()
            #endif
        } label: {
            HStack(spacing: CNSpace.s3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isOn ? CNColor.accentDefault : (isEnabled ? CNColor.bgSurface : CNColor.bgSunken))
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isOn ? .clear : CNColor.borderStrong, lineWidth: 1.5)
                    if isOn {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(CNColor.textOnAccent).transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: 22, height: 22)
                Text(label).cnTextStyle(.body)
                    .foregroundStyle(isOn || !isEnabled ? CNColor.textTertiary : CNColor.textPrimary)
                    .strikethrough(isOn, color: CNColor.textTertiary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: CNSpace.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "Done" : "Not done")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Segmented control (pill slides with matchedGeometryEffect)

public struct CNSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option
    @Namespace private var ns

    public init(_ options: [Option], selection: Binding<Option>, title: @escaping (Option) -> String) {
        self.options = options; _selection = selection; self.title = title
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button { selection = option } label: {
                    Text(title(option)).cnTextStyle(.labelSmall)
                        .foregroundStyle(selected ? CNColor.textPrimary : CNColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CNColor.bgSurface)
                                    .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSunken))
        .cnAnimation(CNMotion.emphasized(0.22), value: selection)
    }
}

// MARK: - Color swatch

public struct ColorSwatch: View {
    let color: HighlightColor
    let isSelected: Bool
    let action: () -> Void

    public init(_ color: HighlightColor, isSelected: Bool, action: @escaping () -> Void) {
        self.color = color; self.isSelected = isSelected; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(color.fill).overlay(Circle().strokeBorder(CNColor.borderStrong)).frame(width: 30, height: 30)
                if isSelected {
                    Circle().strokeBorder(CNColor.textPrimary, lineWidth: 2).frame(width: 42, height: 42)
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.neutral800)
                }
            }
            .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(color.name) highlight, \(color.defaultTag)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .cnAnimation(.easeOut(duration: CNMotion.fast), value: isSelected)
    }
}

public struct ColorSwatchRow: View {
    @Binding var selection: HighlightColor
    public init(selection: Binding<HighlightColor>) { _selection = selection }
    public var body: some View {
        HStack(spacing: 2) {
            ForEach(HighlightColor.allCases) { c in ColorSwatch(c, isSelected: c == selection) { selection = c } }
        }
    }
}

// MARK: - Tag chip

public struct TagChip: View {
    public enum Variant: String, CaseIterable, Sendable { case normal, selected, suggested }
    let text: String
    let variant: Variant
    let action: (() -> Void)?

    public init(_ text: String, variant: Variant = .normal, action: (() -> Void)? = nil) {
        self.text = text; self.variant = variant; self.action = action
    }

    public var body: some View {
        let content = Text(variant == .suggested ? "+ \(text)" : TagLabel.short(text))
            .cnTextStyle(.labelSmall)
            .foregroundStyle(variant == .selected ? CNColor.accentText : CNColor.textSecondary)
            .padding(.horizontal, CNSpace.s3)
            .frame(minHeight: 32)
            .background(Capsule().fill(variant == .selected ? CNColor.accentSubtle : (variant == .suggested ? .clear : CNColor.bgSubtle)))
            .overlay {
                if variant == .selected { Capsule().strokeBorder(CNColor.borderFocus, lineWidth: 1.5) }
                if variant == .suggested { Capsule().strokeBorder(CNColor.borderStrong, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
            }
        if let action {
            Button(action: action) { content }.buttonStyle(.plain)
                .accessibilityLabel(variant == .suggested ? "Add tag \(text)" : "Tag \(text)")
        } else {
            content.accessibilityLabel("Tag \(text)")
        }
    }
}

/// Small non-interactive tag label used inside cards.
public struct MiniTag: View {
    let text: String
    @Environment(\.tagScope) private var scope
    var fill: Color = CNColor.bgSubtle
    var foreground: Color = CNColor.textSecondary
    public init(_ text: String, fill: Color = CNColor.bgSubtle, foreground: Color = CNColor.textSecondary) {
        self.text = text; self.fill = fill; self.foreground = foreground
    }
    public var body: some View {
        Text(TagLabel.short(text, within: scope)).cnTextStyle(.meta).foregroundStyle(foreground)
            .lineLimit(1).truncationMode(.middle)
            .accessibilityLabel(text)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(fill))
    }
}
