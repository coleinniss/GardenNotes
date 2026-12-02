//  Annotations.swift
//  Figma: Annotation Card (Default / Selected / Edit color / Confirm remove / Removed) · Annotation Navigator

import SwiftUI

public struct AnnotationModel: Identifiable, Sendable {
    public let id: UUID
    public var source: String       // "PDF  Ch. 7 Cellular respiration  p. 12"
    public var quote: String
    public var comment: String
    public var color: HighlightColor
    public var tags: [String]
    public init(id: UUID = UUID(), source: String, quote: String, comment: String = "", color: HighlightColor, tags: [String] = []) {
        self.id = id; self.source = source; self.quote = quote; self.comment = comment; self.color = color; self.tags = tags
    }
}

/// Fully interactive annotation card. State is internal so the card behaves like the Figma
/// interactive component; the owner gets callbacks for the actions that change data.
public struct AnnotationCard: View {
    public enum Mode: Sendable, Equatable { case normal, selected, editColor, confirmRemove, removed }

    @Binding var model: AnnotationModel
    @State private var mode: Mode
    var onLocate: () -> Void
    var onRemove: () -> Void
    var onUndo: () -> Void
    var onEditTags: () -> Void
    var onEditNote: () -> Void

    public init(_ model: Binding<AnnotationModel>, initialMode: Mode = .normal,
                onLocate: @escaping () -> Void = {}, onRemove: @escaping () -> Void = {}, onUndo: @escaping () -> Void = {},
                onEditTags: @escaping () -> Void = {}, onEditNote: @escaping () -> Void = {}) {
        _model = model; _mode = State(initialValue: initialMode)
        self.onLocate = onLocate; self.onRemove = onRemove; self.onUndo = onUndo
        self.onEditTags = onEditTags; self.onEditNote = onEditNote
    }

    public var body: some View {
        Group {
            if mode == .removed { removed } else { card }
        }
        .cnAnimation(CNMotion.emphasized(0.22), value: mode)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(model.color.fill).overlay(Circle().strokeBorder(CNColor.borderStrong)).frame(width: 10, height: 10)
                Text(model.source).cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
            }
            Text(model.quote).cnTextStyle(.callout).foregroundStyle(Palette.neutral800)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(model.color.fill))
            if !model.comment.isEmpty { Text(model.comment).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary) }
            if !model.tags.isEmpty { FlowRow(spacing: 6) { ForEach(model.tags, id: \.self) { MiniTag($0) } } }

            switch mode {
            case .selected:
                HStack(spacing: 2) {
                    act("paintpalette", "Color") { mode = .editColor }
                    act("tag", "Tag", onEditTags)
                    act("note.text", "Note", onEditNote)
                    act("scope", "Locate", onLocate)
                    act("trash", "Remove", destructive: true) { mode = .confirmRemove }
                }
                .frame(maxWidth: .infinity)
            case .editColor:
                ColorSwatchRow(selection: Binding(get: { model.color }, set: { newColor in
                    let oldTag = model.color.defaultTag
                    model.color = newColor
                    model.tags = model.tags.map { $0 == oldTag ? newColor.defaultTag : $0 }
                }))
                Text("\(model.color.name) is mapped to \(model.color.defaultTag). Changing the color also changes the tag.")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                Button("Done") { mode = .selected }.cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).buttonStyle(.plain)
            case .confirmRemove:
                VStack(alignment: .leading, spacing: 10) {
                    Text("Remove this highlight and its note? Tags stay on your other notes.")
                        .cnTextStyle(.callout).foregroundStyle(CNColor.errorText)
                    HStack(spacing: 8) {
                        CNButton("Keep", style: .secondary) { mode = .selected }
                        CNButton("Remove", style: .destructive) { mode = .removed; onRemove() }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.errorBg))
                .transition(.opacity.combined(with: .move(edge: .top)))
            default: EmptyView()
            }
        }
        .padding(14)
        .cnCard(border: borderColor, lineWidth: mode == .normal ? 1 : 2)
        .contentShape(Rectangle())
        .onTapGesture { if mode == .normal { mode = .selected } else if mode == .selected { mode = .normal } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Annotation, \(model.color.name): \(model.quote)")
        .accessibilityAction(named: "Locate") { onLocate() }
        .accessibilityAction(named: "Remove") { mode = .confirmRemove }
    }

    private var removed: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.uturn.backward").foregroundStyle(CNColor.textSecondary)
            Text("Highlight removed").cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
            Spacer()
            Button("Undo") { mode = .normal; onUndo() }.cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).buttonStyle(.plain)
                .frame(minHeight: CNSpace.minTarget)
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSubtle))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    private var borderColor: Color {
        switch mode { case .selected, .editColor: CNColor.borderFocus; case .confirmRemove: CNColor.errorBorder; default: CNColor.borderDefault }
    }

    private func act(_ symbol: String, _ title: String, destructive: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 2) { Image(systemName: symbol); Text(title).cnTextStyle(.meta) }
                .foregroundStyle(destructive ? CNColor.errorText : CNColor.textPrimary)
                .frame(maxWidth: .infinity, minHeight: CNSpace.minTarget)
        }.buttonStyle(.plain)
    }
}

// MARK: - Annotation navigator

public struct AnnotationNavigator: View {
    let index: Int      // 0-based
    let total: Int
    let filterTitle: String?
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onFilter: () -> Void

    public init(index: Int, total: Int, filterTitle: String? = nil,
                onPrevious: @escaping () -> Void, onNext: @escaping () -> Void, onFilter: @escaping () -> Void = {}) {
        self.index = index; self.total = total; self.filterTitle = filterTitle
        self.onPrevious = onPrevious; self.onNext = onNext; self.onFilter = onFilter
    }

    public var body: some View {
        HStack(spacing: 4) {
            round("chevron.left", "Previous annotation", onPrevious)
                .keyboardShortcut("[", modifiers: .command)
            Button(action: onFilter) {
                VStack(spacing: 0) {
                    Text(index == total - 1 ? "Last annotation" : "\(index + 1) of \(total)").cnTextStyle(.labelSmall)
                    Text(index == total - 1 ? "Next goes back to the first" : (filterTitle ?? "All colors"))
                        .cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: CNSpace.minTarget)
            }.buttonStyle(.plain)
            round("chevron.right", "Next annotation", onNext)
                .keyboardShortcut("]", modifiers: .command)
        }
        .padding(6)
        .frame(maxWidth: 420)
        .background(Capsule().fill(CNColor.bgSurface))
        .overlay(Capsule().strokeBorder(CNColor.borderDefault))
        .cnElevation(.floating)
    }

    private func round(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
                .background(Circle().fill(CNColor.bgSubtle))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
