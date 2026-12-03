//  ReaderSidebar.swift
//  Left pane of the reader: Pages · Outline · Annotations, and Search while Find is open (RD7).
//  Annotations can be filtered by text, color and tag (RD6) and edited in place (RD3) — no modal.

import SwiftUI
import CaptionNotesUI

struct ReaderSidebar: View {
    @Bindable var model: ReaderModel

    /// Pages, and Search while finding. (The annotations are listed in the notes, as cards; there's no Outline.)
    private var tabs: [ReaderTab] { model.finding ? [.pages, .search] : [.pages] }

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            // One tab needs no tab bar.
            if tabs.count > 1 { tabBar }
            switch model.tab {
            case .pages: PagesGrid(model: model)
            case .outline, .annotations: PagesGrid(model: model)
            case .search: FindResults(model: model)
            }
        }
        .padding([.top, .horizontal], CNSpace.s3)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(CNColor.bgSubtle)
        .overlay(alignment: .trailing) { Rectangle().fill(CNColor.borderDefault).frame(width: 1) }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let selected = model.tab == tab
                Button { model.tab = tab } label: {
                    Text(tab.rawValue).cnTextStyle(.meta)
                        .foregroundStyle(selected ? CNColor.textPrimary : CNColor.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? CNColor.bgSurface : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSunken))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar tabs")
    }
}

// MARK: - Pages

private struct PagesGrid: View {
    let model: ReaderModel

    var body: some View {
        let byPage = Dictionary(grouping: model.annotations, by: \.page)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: CNSpace.s4), GridItem(.flexible())], spacing: CNSpace.s4) {
                    ForEach(0..<model.pageCount, id: \.self) { i in
                        let current = i == model.pageIndex
                        Button { model.go(toPage: i) } label: {
                            VStack(spacing: 6) {
                                Group {
                                    if let image = model.thumbnail(i) { image.resizable().aspectRatio(contentMode: .fit) }
                                    else { Rectangle().fill(CNColor.bgSurface).aspectRatio(0.78, contentMode: .fit) }
                                }
                                .frame(width: 84)
                                .overlay(Rectangle().strokeBorder(current ? CNColor.borderFocus : CNColor.borderDefault,
                                                                  lineWidth: current ? 2 : 1))
                                HStack(spacing: 3) {
                                    Text("\(i + 1)").cnTextStyle(.meta)
                                        .foregroundStyle(current ? CNColor.accentText : CNColor.textSecondary)
                                    ForEach(Array(Set((byPage[i] ?? []).map(\.color))).sorted { $0.rawValue < $1.rawValue }.prefix(3), id: \.self) { c in
                                        Circle().fill(c.fill).overlay(Circle().strokeBorder(CNColor.borderStrong, lineWidth: 0.5))
                                            .frame(width: 6, height: 6)
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(i)
                        .accessibilityLabel("Page \(i + 1)\((byPage[i]?.count ?? 0) > 0 ? ", \(byPage[i]!.count) annotations" : "")")
                        .accessibilityAddTraits(current ? .isSelected : [])
                    }
                }
                .padding(.bottom, CNSpace.s4)
            }
            .onAppear { proxy.scrollTo(model.pageIndex, anchor: .center) }
        }
    }
}

// MARK: - Outline

private struct AnnotationsList: View {
    @Bindable var model: ReaderModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        let all = model.annotations
        let visible = model.visibleAnnotations
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            searchField
            colorFilter
            if model.filter.isActive {
                if !model.allTags.isEmpty {
                    FlowRow(spacing: 6) {
                        ForEach(model.allTags, id: \.self) { tag in
                            let on = model.filter.tags.contains(tag)
                            Button { toggleTag(tag) } label: {
                                ColoredTagChip(tag: tag, selected: on, roomy: true)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { TagColorMenu(tag: tag) }
                            .accessibilityLabel("Filter by \(tag)")
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                HStack {
                    Text("\(visible.count) of \(all.count) annotations").cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                    Spacer()
                    Button("Clear filters") { model.filter = AnnotationFilter() }
                        .buttonStyle(.plain).cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
                }
            }
            if all.isEmpty {
                Text("Select text and pick a color to highlight it. Highlights, notes and drawings show up here.")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            } else if visible.isEmpty {
                Text("No annotations match these filters.").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: CNSpace.s3) {
                            ForEach(visible) { a in
                                AnnotationItem(model: model, annotation: a, onTagTap: toggleTag).id(a.id)
                            }
                        }
                        .padding(.bottom, CNSpace.s4)
                    }
                    .onChange(of: model.focusedID) { _, id in
                        guard let id else { return }
                        withAnimation(CNMotion.standard()) { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: CNSpace.s2) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(CNColor.textSecondary)
            TextField("Search annotations", text: $model.filter.query)
                .textFieldStyle(.plain)
                .cnTextStyle(.footnote)
                .focused($searchFocused)
            if !model.filter.query.isEmpty {
                Button { model.filter.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(CNColor.textTertiary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
            .strokeBorder(searchFocused || !model.filter.query.isEmpty ? CNColor.borderFocus : CNColor.borderDefault,
                          lineWidth: searchFocused || !model.filter.query.isEmpty ? 2 : 1))
    }

    private var colorFilter: some View {
        HStack(spacing: 4) {
            ForEach(HighlightColor.allCases) { c in
                let on = model.filter.colors.contains(c)
                Button {
                    if on { model.filter.colors.remove(c) } else { model.filter.colors.insert(c) }
                } label: {
                    Circle().fill(c.fill).overlay(Circle().strokeBorder(CNColor.borderStrong))
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(CNColor.textPrimary, lineWidth: on ? 2 : 0).padding(-3))
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("\(c.name)  \(c.defaultTag)")
                .accessibilityLabel("Show \(c.name) only")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func toggleTag(_ tag: String) {
        if model.filter.tags.contains(tag) { model.filter.tags.remove(tag) } else { model.filter.tags.insert(tag) }
    }
}

/// Figma "Annotation Item": color + type + page, the marked text with a color bar, comment, tags.
/// Double-tap (or Return on the page) edits it in place: comment, tags with suggestions, Done, Add to notes.
struct AnnotationItem: View {
    let model: ReaderModel
    let annotation: ReaderAnnotation
    let onTagTap: (String) -> Void
    @State private var newTag = ""
    @State private var addingTag = false
    @FocusState private var commentFocused: Bool
    @FocusState private var tagFocused: Bool

    private var isEditing: Bool { model.editingID == annotation.id }
    private var isFocused: Bool { model.focusedID == annotation.id }
    private var barColor: Color { annotation.kind == .ink ? inkSwatch(annotation.inkColor) : annotation.color.fill }

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            header
            if annotation.kind == .area, let image = model.areaImage(annotation) {
                image.resizable().aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 120)
                    .clipShape(RoundedRectangle(cornerRadius: CNRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: CNRadius.sm).strokeBorder(CNColor.borderDefault))
                    .accessibilityLabel("Image from page \(annotation.page + 1)")
            }
            if isEditing, annotation.kind == .note || annotation.kind == .text {
                editor(annotation.kind == .note ? "Write a note" : "Text on the page",
                       text: annotation.kind == .note ? annotation.comment : annotation.quote) { value in
                    model.update(annotation.id) { if $0.kind == .note { $0.comment = value } else { $0.quote = value } }
                }
            } else {
                HStack(alignment: .top, spacing: CNSpace.s2) {
                    RoundedRectangle(cornerRadius: 2).fill(barColor).frame(width: 3)
                    Text(LinkedText.attributed(annotation.displayText)).cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                        .lineLimit(isEditing ? nil : 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if isEditing, annotation.kind != .note, annotation.kind != .text {
                editor("Add a comment", text: annotation.comment) { value in model.update(annotation.id) { $0.comment = value } }
            } else if annotation.showsSeparateComment {
                Text(LinkedText.attributed(annotation.comment)).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            tags
            if isEditing { editActions }
        }
        .padding(CNSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
            .strokeBorder(isEditing || isFocused ? CNColor.borderFocus : CNColor.borderDefault, lineWidth: isEditing || isFocused ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.edit(annotation.id) }
        .onTapGesture { if !isEditing { model.focus(annotation.id) } }
        .opensNoteLinks()
        .contextMenu { menu }
        .modifier(DraggableQuote(text: model.attachment.map { "\n" + annotation.quoteMarkdown(in: $0) + "\n" }, enabled: !isEditing,
                                 preview: NoteMarkup.plainLinks(annotation.displayText), color: barColor))
        .accessibilityElement(children: isEditing ? .contain : .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAction(named: "Edit") { model.edit(annotation.id) }
        .accessibilityAction(named: "Add to notes") { model.addToNotes(annotation) }
        .accessibilityAction(named: "Remove") { model.delete(annotation.id) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(barColor)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(CNColor.borderStrong))
                .frame(width: 12, height: 12)
            Text(annotation.kind.title).cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
            Spacer()
            Text("p. \(annotation.page + 1)").cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
        }
    }

    private func editor(_ prompt: String, text: String, set: @escaping (String) -> Void) -> some View {
        TextField(prompt, text: Binding(get: { text }, set: set), axis: .vertical)
            .textFieldStyle(.plain)
            .cnTextStyle(.footnote)
            .foregroundStyle(CNColor.textPrimary)
            .lineLimit(2...10)
            .focused($commentFocused)
            .padding(.horizontal, CNSpace.s3).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).strokeBorder(CNColor.borderFocus, lineWidth: 2))
            .onAppear { commentFocused = true }
            .onKeyPress(.escape) { model.finishEditing(); return .handled }
    }

    private var tags: some View {
        let showsAdd = isEditing
        return Group {
            if !annotation.tags.isEmpty || showsAdd {
                FlowRow(spacing: 6) {
                    ForEach(annotation.tags, id: \.self) { tag in
                        if isEditing {
                            Button { model.removeTag(tag, from: annotation.id) } label: {
                                HStack(spacing: 3) {
                                    Text(tag)
                                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                                }
                                .cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(CNColor.bgSubtle))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove tag \(tag)")
                        } else {
                            Button { onTagTap(tag) } label: { ColoredTagChip(tag: tag) }
                                .buttonStyle(.plain)
                                .contextMenu { TagColorMenu(tag: tag) }
                                .help("Show only \(tag)  \(InputWords.secondaryClick) for a color")
                                .accessibilityLabel("Filter by \(tag)")
                        }
                    }
                    if showsAdd { addTag }
                }
                if isEditing, addingTag {
                    let suggestions = model.tagSuggestions(for: newTag, excluding: annotation.tags)
                    if !suggestions.isEmpty {
                        FlowRow(spacing: 6) {
                            ForEach(suggestions, id: \.self) { s in
                                Button { model.addTag(s, to: annotation.id); newTag = "" } label: {
                                    Text("+ \(s)").cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .overlay(Capsule().strokeBorder(CNColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Add tag \(s)")
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var addTag: some View {
        if addingTag {
            TextField("#tag", text: $newTag)
                .textFieldStyle(.plain)
                .cnTextStyle(.meta)
                .frame(width: 96)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(CNColor.borderFocus, lineWidth: 1.5))
                .focused($tagFocused)
                .onAppear { tagFocused = true }
                .onSubmit {
                    model.addTag(newTag, to: annotation.id)
                    newTag = ""
                }
                .onKeyPress(.escape) { addingTag = false; newTag = ""; return .handled }
        } else {
            Button { addingTag = true } label: {
                Text("+ Add tag").cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay(Capsule().strokeBorder(CNColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            }
            .buttonStyle(.plain)
        }
    }

    private var editActions: some View {
        HStack(spacing: CNSpace.s4) {
            Button("Done") {
                if !newTag.isEmpty { model.addTag(newTag, to: annotation.id) }
                newTag = ""
                addingTag = false
                model.finishEditing()
            }
            .keyboardShortcut(.return, modifiers: .command)
            Button("Add to notes") { model.addToNotes(annotation) }
            Spacer()
            Menu {
                ForEach(HighlightColor.allCases) { c in
                    Button("\(c.name)  \(c.defaultTag)") { model.setColor(c, for: annotation.id) }
                }
            } label: {
                Image(systemName: "paintpalette").foregroundStyle(CNColor.textSecondary)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Change color")
        }
        .buttonStyle(.plain)
        .cnTextStyle(.labelSmall)
        .foregroundStyle(CNColor.accentText)
        .frame(minHeight: 32)
    }

    @ViewBuilder private var menu: some View {
        Button("Edit", systemImage: "pencil") { model.edit(annotation.id) }
        Button("Add to Reading Notes", systemImage: "doc.badge.plus") { model.addToNotes(annotation) }
        Button("Copy with Citation", systemImage: "doc.on.doc") { model.copy(annotation) }
        Menu("Color") {
            ForEach(HighlightColor.allCases) { c in
                Button("\(c.name)  \(c.defaultTag)") { model.setColor(c, for: annotation.id) }
            }
        }
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) { model.delete(annotation.id) }
    }

    private var accessibilityText: String {
        var parts = ["\(annotation.color.name) \(annotation.kind.title.lowercased()), page \(annotation.page + 1)", NoteMarkup.plainLinks(annotation.displayText)]
        if annotation.showsSeparateComment { parts.append("Comment: \(NoteMarkup.plainLinks(annotation.comment))") }
        if !annotation.tags.isEmpty { parts.append("Tags: \(annotation.tags.joined(separator: ", "))") }
        return parts.joined(separator: ". ")
    }
}

/// Drag an annotation onto the reading note (or anywhere that takes text) to quote it with its citation.
/// Dragging a card carries its quote. The preview is a plain snippet of the quote, not the card itself,
/// so it never shows the card's focus ring or press highlight — it's just the thing being dragged.
private struct DraggableQuote: ViewModifier {
    let text: String?
    let enabled: Bool
    let preview: String
    let color: Color
    func body(content: Content) -> some View {
        if enabled, let text {
            content.draggable(text) {
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3)
                    Text(preview).font(.system(size: 13, design: .rounded)).foregroundStyle(CNColor.textPrimary)
                        .lineLimit(3)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 220, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(CNColor.bgSurface))
            }
        } else {
            content
        }
    }
}

/// A tag in the reader, filled with its tag color (light tint, like tag bubbles in notes). Uncolored tags stay neutral.
struct ColoredTagChip: View {
    let tag: String
    var selected = false
    var roomy = false
    @Environment(NoteStore.self) private var store

    var body: some View {
        let color = store.color(for: tag)?.color
        HStack(spacing: 4) {
            if let color { Circle().fill(color).frame(width: 6, height: 6) }
            Text(TagLabel.short(tag)).lineLimit(1).accessibilityLabel(tag)
        }
        .cnTextStyle(.meta)
        .foregroundStyle(selected ? CNColor.accentText : (color == nil ? CNColor.textSecondary : CNColor.textPrimary))
        .padding(.horizontal, roomy ? 10 : 8).padding(.vertical, roomy ? 5 : 3)
        .background(Capsule().fill(color.map { $0.opacity(0.18) } ?? (roomy ? CNColor.bgSurface : CNColor.bgSubtle)))
        .overlay(Capsule().strokeBorder(selected ? CNColor.borderFocus : (roomy ? CNColor.borderDefault : .clear),
                                        lineWidth: selected ? 1.5 : 1))
    }
}

// MARK: - Find results (RD7)

private struct FindResults: View {
    let model: ReaderModel

    var body: some View {
        let q = model.findQuery.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            if q.isEmpty {
                Text("Type in the Find field to search this PDF.").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            } else {
                Text(model.matches.isEmpty ? "No matches for “\(q)”" : "\(model.matches.count) match\(model.matches.count == 1 ? "" : "es") for “\(q)”")
                    .cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: CNSpace.s2) {
                            ForEach(model.matches) { m in
                                let current = m.id == model.matchIndex
                                Button { model.showMatch(m.id) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("p. \(m.page + 1)").cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                                        (Text(m.before) + Text(m.match).bold().foregroundColor(CNColor.accentText) + Text(m.after))
                                            .cnTextStyle(.footnote).foregroundStyle(CNColor.textPrimary)
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                                        .fill(current ? CNColor.accentSubtle : CNColor.bgSurface))
                                    .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                                        .strokeBorder(current ? CNColor.borderFocus : .clear, lineWidth: 1.5))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(m.id)
                                .accessibilityLabel("Page \(m.page + 1): \(m.before)\(m.match)\(m.after)")
                                .accessibilityAddTraits(current ? .isSelected : [])
                            }
                        }
                    }
                    .onChange(of: model.matchIndex) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
                }
                if !model.matches.isEmpty {
                    Text("Return: next  Shift-Return: previous").cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
                        .padding(.bottom, CNSpace.s3)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
