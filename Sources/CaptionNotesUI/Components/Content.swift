//  Content.swift
//  Figma: Nav Row · Note Cell · Caption Line · Link Preview · Image Block
//  Components take plain value types so they can be tested without Core Data.

import SwiftUI

// MARK: - Nav row (sidebar / library)

public struct NavRow: View {
    let title: String
    let symbol: String
    let count: Int?
    let isSelected: Bool
    let indent: Int
    let indentStep: CGFloat
    let iconTint: Color?
    /// - Parameter iconTint: colors the icon (e.g. a color-coded tag). Defaults to the standard icon color.
    public init(_ title: String, symbol: String, count: Int? = nil, isSelected: Bool = false, indent: Int = 0, indentStep: CGFloat = 20, iconTint: Color? = nil) {
        self.title = title; self.symbol = symbol; self.count = count; self.isSelected = isSelected; self.indent = indent; self.indentStep = indentStep; self.iconTint = iconTint
    }
    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(iconTint ?? (isSelected ? CNColor.accentText : CNColor.textSecondary))
            Text(title).cnTextStyle(.callout).foregroundStyle(isSelected ? CNColor.accentText : CNColor.textPrimary)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if let count { Text("\(count)").cnTextStyle(.footnote).foregroundStyle(isSelected ? CNColor.accentText : CNColor.textTertiary) }
        }
        .padding(.leading, 10 + CGFloat(indent) * indentStep).padding(.trailing, 10)
        .frame(minHeight: CNSpace.minTarget)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(isSelected ? CNColor.accentSubtle : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Note cell

public struct NoteCellModel: Identifiable, Sendable {
    public enum Kind: Sendable { case note, liveSession(minutes: Int), pdf(highlights: Int), image(count: Int) }
    public let id: UUID
    public var kind: Kind
    public var title: String
    public var snippet: String
    public var tags: [String]
    public var timeText: String
    /// Optional color per tag (color-coded tags). Tags without an entry use the neutral style.
    public var tagColors: [String: Color]
    /// Pass the backing record's id so lists keep identity across updates.
    public init(id: UUID = UUID(), kind: Kind, title: String, snippet: String, tags: [String], timeText: String,
                tagColors: [String: Color] = [:]) {
        self.id = id; self.kind = kind; self.title = title; self.snippet = snippet; self.tags = tags; self.timeText = timeText
        self.tagColors = tagColors
    }
}

public struct NoteCell: View {
    /// `.card` is the Figma Note Cell; `.row` drops the card for lists separated by dividers.
    public enum Style: Sendable { case card, row }
    let model: NoteCellModel
    let style: Style
    public init(_ model: NoteCellModel, style: Style = .card) { self.model = model; self.style = style }
    /// A note with many tags shows the first few, then "+N more" to show the rest here.
    @State private var showsAllTags = false
    public static let tagsShown = 4

    /// Which tags show: all of them when there are only one or two past the limit (or they were opened).
    public static func shownTags(_ tags: [String], all: Bool) -> (tags: [String], hidden: Int) {
        if all || tags.count <= tagsShown + 2 { return (tags, 0) }
        return (Array(tags.prefix(tagsShown)), tags.count - tagsShown)
    }
    /// The small icon left of a note's title, its color, and what it says to VoiceOver. The same icons as the
    /// sidebar (Live sessions, PDFs). Shared with the Tagged parts list.
    public static func kindIcon(_ kind: NoteCellModel.Kind) -> (symbol: String, color: Color, label: String) {
        switch kind {
        case .note: ("note.text", CNColor.textTertiary, "Note")
        case .liveSession(let m): ("captions.bubble", CNColor.errorText, "Live session, \(m) minutes")
        case .pdf(let h): ("doc.richtext", CNColor.accentText, h > 0 ? "PDF, \(h) highlight\(h == 1 ? "" : "s")" : "PDF")
        case .image(let c): ("photo", CNColor.successText, "Images, \(c) photo\(c == 1 ? "" : "s")")
        }
    }

    /// Where the title starts after its icon, so the lines under it line up with the title.
    public static let titleInset: CGFloat = 24

    /// Icon, title and time on one line.
    public static func titleRow(kind: NoteCellModel.Kind, title: String, time: String, titleStyle: CNTextStyle = .bodyEmphasis) -> some View {
        let icon = kindIcon(kind)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(icon.color)
                .frame(width: 16).accessibilityLabel(icon.label)
            Text(title).cnTextStyle(titleStyle).foregroundStyle(CNColor.textPrimary).lineLimit(2)
            Spacer(minLength: 8)
            Text(time).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Self.titleRow(kind: model.kind, title: model.title, time: model.timeText)
            if !model.snippet.isEmpty {
                Text(model.snippet).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary).lineLimit(2)
                    .padding(.leading, Self.titleInset)
            }
            if !model.tags.isEmpty {
                let shown = Self.shownTags(model.tags, all: showsAllTags)
                FlowRow(spacing: 6) {
                    ForEach(shown.tags, id: \.self) { tag in
                        if let color = model.tagColors[tag] {
                            MiniTag(tag, fill: color.opacity(0.16), foreground: CNColor.textPrimary)
                        } else {
                            MiniTag(tag)
                        }
                    }
                    if shown.hidden > 0 || (showsAllTags && model.tags.count > Self.tagsShown + 2) {
                        Button {
                            withAnimation(CNMotion.standard()) { showsAllTags.toggle() }
                        } label: {
                            MiniTag(shown.hidden > 0 ? "+\(shown.hidden) more" : "Show less",
                                    fill: CNColor.accentSubtle, foreground: CNColor.accentText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(shown.hidden > 0 ? "Show \(shown.hidden) more tags" : "Show fewer tags")
                    }
                }
                .padding(.top, 6)
                .padding(.leading, Self.titleInset)
            }
        }
        .padding(.horizontal, style == .card ? CNSpace.s4 : CNSpace.s1)
        .padding(.vertical, style == .card ? 14 : CNSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if style == .card { RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(CNColor.bgSurface) }
        }
        .overlay {
            if style == .card { RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).strokeBorder(CNColor.borderDefault) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Caption line

public struct CaptionLineModel: Identifiable, Sendable {
    public let id = UUID()
    public var speaker: String
    public var time: String
    public var text: String
    /// Ranges (in `text`) with low recognizer confidence.
    public var lowConfidence: [Range<String.Index>]
    public var isFinal: Bool
    public var highlight: HighlightColor?
    public var tag: String?
    public init(speaker: String, time: String, text: String, lowConfidence: [Range<String.Index>] = [], isFinal: Bool = true,
                highlight: HighlightColor? = nil, tag: String? = nil) {
        self.speaker = speaker; self.time = time; self.text = text; self.lowConfidence = lowConfidence
        self.isFinal = isFinal; self.highlight = highlight; self.tag = tag
    }
}

public struct CaptionLine: View {
    let model: CaptionLineModel
    let isSelected: Bool
    var onColor: () -> Void = {}
    var onTag: () -> Void = {}
    var onNote: () -> Void = {}
    var onToNotes: () -> Void = {}
    @Environment(\.readerSettings) private var reader

    public init(_ model: CaptionLineModel, isSelected: Bool = false, onColor: @escaping () -> Void = {}, onTag: @escaping () -> Void = {},
                onNote: @escaping () -> Void = {}, onToNotes: @escaping () -> Void = {}) {
        self.model = model; self.isSelected = isSelected
        self.onColor = onColor; self.onTag = onTag; self.onNote = onNote; self.onToNotes = onToNotes
    }

    private var attributed: AttributedString {
        var a = AttributedString(model.text)
        for r in model.lowConfidence {
            if let ar = Range(r, in: a) {
                a[ar].underlineStyle = Text.LineStyle(pattern: .dot, color: CNColor.warningText)
                a[ar].foregroundColor = CNColor.warningText
            }
        }
        return a
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.speaker).cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
                Text(model.time).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
            }
            Text(attributed)
                .cnTextStyle(.captionLive, size: reader.captionSize)
                .foregroundStyle(model.isFinal ? CNColor.textPrimary : CNColor.textSecondary)
                .padding(.horizontal, model.highlight == nil ? 0 : 4)
                .background(RoundedRectangle(cornerRadius: 4).fill(model.highlight?.fill ?? .clear))
            if let tag = model.tag { MiniTag(tag) }
            if !model.lowConfidence.isEmpty {
                Text("Dotted = low confidence. Tap to correct.").cnTextStyle(.footnote).foregroundStyle(CNColor.warningText)
            }
            if isSelected {
                HStack(spacing: 4) {
                    action("paintpalette", "Color", onColor)
                    action("tag", "Tag", onTag)
                    action("note.text", "Note", onNote)
                    action("plus", "To notes", onToNotes)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, CNSpace.s4).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(isSelected ? CNColor.accentSubtle : .clear))
        .cnAnimation(CNMotion.standard(0.16), value: isSelected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(model.speaker) at \(model.time): \(model.text)")
    }

    private func action(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 2) { Image(systemName: symbol); Text(title).cnTextStyle(.meta) }
                .foregroundStyle(CNColor.accentText).frame(width: 60, height: CNSpace.minTarget)
        }.buttonStyle(.plain)
    }
}

// MARK: - Link preview

public enum LinkPreviewModel: Sendable {
    case noteLink(title: String)
    case webLink(url: String)
    case webCard(title: String, site: String, description: String)
    case pdfCard(title: String, pages: Int, highlights: Int, linkedTo: String?)
    case loading
    case failed(site: String)
}

public struct LinkPreview: View {
    let model: LinkPreviewModel
    let thumbnail: Image?
    let onRetry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmer = false
    /// - Parameter thumbnail: real first-page / site image. Without one the card shows the wireframe placeholder.
    public init(_ model: LinkPreviewModel, thumbnail: Image? = nil, onRetry: @escaping () -> Void = {}) {
        self.model = model; self.thumbnail = thumbnail; self.onRetry = onRetry
    }

    public var body: some View {
        switch model {
        case .noteLink(let title):
            Label(title, systemImage: "doc").cnTextStyle(.callout).foregroundStyle(CNColor.accentText)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: CNRadius.sm).fill(CNColor.accentSubtle))
                .accessibilityLabel("Link to note \(title)")
        case .webLink(let url):
            Label(url, systemImage: "link").cnTextStyle(.callout).foregroundStyle(CNColor.accentText).underline()
        case .webCard(let title, let site, let desc):
            card(width: 96, kind: "WEBSITE  \(site.uppercased())", title: title, detail: desc)
        case .pdfCard(let title, let pages, let highlights, let linked):
            card(width: 56, kind: Self.pdfKind(pages: pages, highlights: highlights), title: title, detail: linked.map { "Linked to \($0)" } ?? "")
        case .loading:
            HStack(spacing: CNSpace.s3) {
                RoundedRectangle(cornerRadius: 8).fill(CNColor.bgSunken).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach([80.0, 200, 150], id: \.self) { w in Capsule().fill(CNColor.bgSunken).frame(width: w, height: 10) }
                }
                Spacer()
            }
            .opacity(shimmer ? 0.5 : 1)
            .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { shimmer = true } } }
            .padding(CNSpace.s3).cnCard()
            .accessibilityLabel("Loading preview")
        case .failed(let site):
            HStack(spacing: CNSpace.s3) {
                Image(systemName: CNFeedback.warning.symbol).foregroundStyle(CNColor.warningText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Couldn’t load a preview").cnTextStyle(.bodyEmphasis)
                    Text("\(site)  showing as a link instead").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                }
                Spacer()
                Button("Retry", action: onRetry).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).buttonStyle(.plain)
            }
            .padding(CNSpace.s3).cnCard(border: CNColor.warningBorder)
        }
    }

    /// "PDF · 34 PAGES · 12 HIGHLIGHTS"; highlights are left out until there are some.
    public static func pdfKind(pages: Int, highlights: Int) -> String {
        var parts = ["PDF", "\(pages) PAGE\(pages == 1 ? "" : "S")"]
        if highlights > 0 { parts.append("\(highlights) HIGHLIGHT\(highlights == 1 ? "" : "S")") }
        return parts.joined(separator: "  ")
    }

    private func card(width: CGFloat, kind: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: CNSpace.s3) {
            if let thumbnail {
                thumbnail.resizable().aspectRatio(contentMode: .fill)
                    .frame(width: width, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: CNRadius.md))
                    .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderDefault))
                    .accessibilityHidden(true)
            } else {
                Placeholder(width: width, height: 72)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(kind).cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                Text(title).cnTextStyle(.bodyEmphasis).foregroundStyle(CNColor.textPrimary)
                if !detail.isEmpty { Text(detail).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(CNSpace.s3).cnCard()
        .accessibilityElement(children: .combine)
    }
}

/// Wireframe image placeholder (crossed box). Swap for AsyncImage / thumbnails in the app.
public struct Placeholder: View {
    let width: CGFloat?
    let height: CGFloat
    public init(width: CGFloat? = nil, height: CGFloat) { self.width = width; self.height = height }
    public var body: some View {
        RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.bgSunken)
            .overlay(GeometryReader { g in
                Path { p in
                    p.move(to: .zero); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                    p.move(to: CGPoint(x: g.size.width, y: 0)); p.addLine(to: CGPoint(x: 0, y: g.size.height))
                }.stroke(CNColor.borderStrong, lineWidth: 1)
            })
            .clipShape(RoundedRectangle(cornerRadius: CNRadius.md))
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}

// MARK: - Image block

public struct ImageBlock: View {
    public enum State: Sendable, Equatable { case uploading(progress: Double), ready, selected, failed(reason: String) }
    let state: State
    var onAction: (String) -> Void = { _ in }
    var onRetry: () -> Void = {}
    public init(_ state: State, onAction: @escaping (String) -> Void = { _ in }, onRetry: @escaping () -> Void = {}) {
        self.state = state; self.onAction = onAction; self.onRetry = onRetry
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Placeholder(height: 220)
                .opacity({ if case .uploading = state { return 0.6 } else { return 1 } }())
                .overlay(RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(borderColor, lineWidth: borderWidth))
            switch state {
            case .uploading(let p):
                ProgressView(value: p).tint(CNColor.accentDefault)
                Text("Adding image  \(Int(p * 100))%").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            case .ready:
                Text("Add a caption…").cnTextStyle(.footnote).foregroundStyle(CNColor.textTertiary)
            case .selected:
                HStack(spacing: 2) {
                    tool("crop", "Crop"); tool("pencil.tip", "Mark up"); tool("tag", "Tag"); tool("text.viewfinder", "Text (OCR)")
                    tool("trash", "Delete", destructive: true)
                }
                .padding(4).cnCard().cnElevation(.floating)
            case .failed(let reason):
                HStack(spacing: 8) {
                    Label(reason, systemImage: CNFeedback.error.symbol).cnTextStyle(.footnote).foregroundStyle(CNColor.errorText)
                    Button("Retry", action: onRetry).cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).buttonStyle(.plain)
                }
            }
        }
    }
    private var borderColor: Color {
        switch state { case .selected: CNColor.borderFocus; case .failed: CNColor.errorBorder; default: .clear }
    }
    private var borderWidth: CGFloat { if case .selected = state { return 3 }; if case .failed = state { return 2 }; return 0 }
    private func tool(_ symbol: String, _ title: String, destructive: Bool = false) -> some View {
        Button { onAction(title) } label: {
            VStack(spacing: 2) { Image(systemName: symbol); Text(title).cnTextStyle(.meta) }
                .foregroundStyle(destructive ? CNColor.errorText : CNColor.textPrimary)
                .frame(minWidth: 56, minHeight: CNSpace.minTarget)
        }.buttonStyle(.plain)
    }
}
