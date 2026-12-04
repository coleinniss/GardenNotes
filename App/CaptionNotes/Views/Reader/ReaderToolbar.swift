//  ReaderToolbar.swift
//  Figma 17 · reader toolbar: panes, back, title, the eight tools + current color, page, zoom, Find (RD7).
//  Also the floating pieces over the page: Selection Menu (RD2), sticky note (RD4), ink bar (RD5), filter navigator (RD6).

import SwiftUI
import CaptionNotesUI

struct ReaderToolbar: View {
    @Bindable var model: ReaderModel
    let backTitle: String
    let title: String
    let sidebarShown: Bool
    let notesShown: Bool
    let onBack: () -> Void
    let onToggleSidebar: () -> Void
    let onToggleNotes: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                leading
                Spacer(minLength: CNSpace.s3)
                tools
                Spacer(minLength: CNSpace.s3)
                trailing
            }
            .frame(height: 52)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    leading
                    Spacer(minLength: CNSpace.s2)
                    trailing
                }
                .frame(height: 52)
                tools.padding(.bottom, 6)
            }
        }
        .padding(.horizontal, CNSpace.s3)
        .background(CNColor.bgSurface)
        .overlay(alignment: .bottom) { Rectangle().fill(CNColor.borderDefault).frame(height: 1) }
    }

    private var leading: some View {
        HStack(spacing: 6) {
            Button(action: onBack) {
                Text("‹ \(backTitle)").cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentText).lineLimit(1)
                    .frame(minHeight: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to \(backTitle)")
            .layoutPriority(1)
        }
    }

    private var tools: some View {
        HStack(spacing: 2) {
            // Pages first, then the marking tools.
            Button(action: onToggleSidebar) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(sidebarShown ? CNColor.accentText : CNColor.textPrimary)
                    .frame(width: 44, height: 40)
                    .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                        .fill(sidebarShown ? CNColor.accentSubtle : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(sidebarShown ? "Hide pages" : "Show pages")
            .accessibilityLabel(sidebarShown ? "Hide pages" : "Show pages")
            .accessibilityAddTraits(sidebarShown ? .isSelected : [])
            Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 24).padding(.horizontal, 2)
            ForEach(ReaderTool.allCases) { tool in
                let active = model.tool == tool
                Button { model.tool = tool } label: {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(active ? CNColor.accentText : CNColor.textPrimary)
                        .frame(width: 44, height: 40)
                        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous)
                            .fill(active ? CNColor.accentSubtle : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(tool.title) (\(tool.key.uppercased()))")
                .accessibilityLabel("\(tool.title) tool")
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityHint("Shortcut: \(tool.key.uppercased())")
            }
            Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 24).padding(.horizontal, 2)
            currentColor
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CNColor.bgSubtle))
    }

    /// The pen color while inking; otherwise the code new highlights and underlines get (from the codebook, as in
    /// a live session): its color, its #tag, and a card in the notes.
    @ViewBuilder private var currentColor: some View {
        @Bindable var model = model
        let code = model.currentCode
        Menu {
            if model.tool == .ink {
                ForEach(InkColor.allCases) { c in
                    Button { model.inkColor = c } label: { Label(c.name, systemImage: model.inkColor == c ? "checkmark" : "circle.fill") }
                }
            } else {
                Section(model.codebooks.selected.name) {
                    ForEach(model.codebooks.selected.codes) { c in
                        Button { model.pick(c) } label: {
                            Label("\(c.name)   \(c.tag)", systemImage: c.tag == code.tag ? "checkmark" : "circle.fill")
                        }
                    }
                }
                Divider()
                Picker("Codebook", selection: $model.codebooks.selectedName) {
                    ForEach(model.codebooks.all) { Text($0.name).tag($0.name) }
                }
                Button("Edit codebooks…") { model.showsCodebooks = true }
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.tool == .ink ? inkSwatch(model.inkColor) : code.color.fill)
                    .overlay(Circle().strokeBorder(CNColor.borderStrong))
                    .frame(width: 18, height: 18)
                if model.tool != .ink {
                    Text(code.name).font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(CNColor.textPrimary)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(CNColor.textTertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help(model.tool == .ink ? "Ink color" : "Code for the highlighter and underline: \(code.tag)")
        .accessibilityLabel(model.tool == .ink ? "Ink color, \(model.inkColor.name)" : "Code, \(code.name)")
    }

    @ViewBuilder private var trailing: some View {
        if model.finding {
            FindField(model: model)
            squareButton("sidebar.right", label: notesShown ? "Hide reading notes" : "Show reading notes",
                         active: notesShown, action: onToggleNotes)
        } else {
            HStack(spacing: 2) {
                Text("\(model.pageIndex + 1) / \(max(model.pageCount, 1))")
                    .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textSecondary).monospacedDigit()
                    .fixedSize()
                    .padding(.trailing, 6)
                    .accessibilityLabel("Page \(model.pageIndex + 1) of \(model.pageCount)")
                squareButton("minus", label: "Zoom out") { model.zoom(1 / 1.1) }
                Text("\(model.zoomPercent)%").cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                    .monospacedDigit().fixedSize()
                    .accessibilityLabel("Zoom \(model.zoomPercent) percent")
                squareButton("plus", label: "Zoom in") { model.zoom(1.1) }
                squareButton("magnifyingglass", label: "Find in PDF") { model.startFind() }
                squareButton("sidebar.right", label: notesShown ? "Hide reading notes" : "Show reading notes",
                             active: notesShown, action: onToggleNotes)
            }
        }
    }

    private func squareButton(_ symbol: String, label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? CNColor.accentText : CNColor.textPrimary)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(active ? CNColor.accentSubtle : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

func inkSwatch(_ c: InkColor) -> Color {
    let (r, g, b) = c.rgb
    return Color(red: r, green: g, blue: b)
}

// MARK: - Find in PDF (RD7)

struct FindField: View {
    @Bindable var model: ReaderModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: CNSpace.s2) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(CNColor.textSecondary)
            TextField("Find in PDF", text: $model.findQuery)
                .textFieldStyle(.plain)
                .cnTextStyle(.labelSmall)
                .focused($focused)
                .onSubmit { model.stepMatch(1) }
                .onChange(of: model.findQuery) { model.runFind() }
                // Return / Shift-Return step through matches (Mac, and iPad with a keyboard).
                .onKeyPress(.return, phases: .down) { press in
                    model.stepMatch(press.modifiers.contains(.shift) ? -1 : 1)
                    return .handled
                }
                .onKeyPress(.escape) { model.closeFind(); return .handled }
                .accessibilityLabel("Find in PDF")
            if !model.findQuery.isEmpty {
                Text(model.matches.isEmpty ? "No matches" : "\(model.matchIndex + 1) of \(model.matches.count)")
                    .cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary).monospacedDigit().fixedSize()
            }
            Button { model.stepMatch(-1) } label: { Image(systemName: "chevron.up").frame(width: 24, height: 28) }
                .buttonStyle(.plain).accessibilityLabel("Previous match").disabled(model.matches.isEmpty)
            Button { model.stepMatch(1) } label: { Image(systemName: "chevron.down").frame(width: 24, height: 28) }
                .buttonStyle(.plain).accessibilityLabel("Next match").disabled(model.matches.isEmpty)
            Button { model.closeFind() } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(CNColor.textTertiary).frame(width: 24, height: 28)
            }
            .buttonStyle(.plain).accessibilityLabel("Close Find")
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(CNColor.textPrimary)
        .padding(.horizontal, CNSpace.s3)
        .frame(width: 290, height: 40)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).strokeBorder(CNColor.borderFocus, lineWidth: 2))
        .onAppear { focused = true }
        .onChange(of: model.findFocusToken) { focused = true }
    }
}

// MARK: - Selection Menu (RD2)

struct SelectionMenu: View {
    @Bindable var model: ReaderModel

    var body: some View {
        HStack(spacing: 0) {
            // The codebook's codes, as in a live session: one click highlights in the code's color, tags it and
            // quotes it into the notes at the caret.
            HStack(spacing: 4) {
                ForEach(model.codebooks.selected.codes) { code in
                    Button { model.code(code) } label: {
                        Text(code.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.black.opacity(0.85))
                            .padding(.horizontal, 9)
                            .frame(minHeight: 24)
                            .background(Capsule().fill(code.color.fill))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Highlight as \(code.tag) and add it to the notes")
                    .accessibilityLabel("Code as \(code.name)")
                }
                Menu {
                    Picker("Codebook", selection: $model.codebooks.selectedName) {
                        ForEach(model.codebooks.all) { Text($0.name).tag($0.name) }
                    }
                    Divider()
                    Button("Edit codebooks…") { model.showsCodebooks = true }
                } label: {
                    Image(systemName: "book.closed").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CNColor.textSecondary)
                        .frame(width: 26, height: 44).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Codebook: \(model.codebooks.selected.name)")
                .accessibilityLabel("Codebook: \(model.codebooks.selected.name)")
            }
            Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 28).padding(.horizontal, CNSpace.s2)
            action("underline", "Underline") { model.code(model.currentCode, kind: .underline) }
            action("note.text", "Note") { model.noteOnSelection() }
            action("doc.on.doc", "Copy") { model.copySelection() }
            action("doc.badge.plus", "To notes") { model.selectionToNotes() }
        }
        .padding(.horizontal, CNSpace.s3)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).strokeBorder(CNColor.borderDefault))
        .cnElevation(.floating)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selection menu")
    }

    private func action(_ symbol: String, _ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                Text(title).cnTextStyle(.meta)
            }
            .foregroundStyle(CNColor.textPrimary)
            .padding(.horizontal, 7)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sticky note / text box beside the page (RD4)

struct StickyEditor: View {
    let model: ReaderModel
    let annotation: ReaderAnnotation
    @FocusState private var focused: Bool

    var body: some View {
        let isText = annotation.kind == .text
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Label(isText ? "Text  now" : "Note  now", systemImage: isText ? "textformat" : "note.text")
                .cnTextStyle(.meta).foregroundStyle(CNColor.textPrimary)
            TextField(isText ? "Type on the page" : "Write a note", text: Binding(
                get: { isText ? annotation.quote : annotation.comment },
                set: { value in model.update(annotation.id) { if isText { $0.quote = value } else { $0.comment = value } } }
            ), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(Palette.neutral800)
            .lineLimit(2...8)
            .focused($focused)
            HStack(spacing: CNSpace.s3) {
                Button("Done") { model.closeSticky() }
                    .buttonStyle(.plain).cnTextStyle(.meta).foregroundStyle(CNColor.accentText)
                    .keyboardShortcut(.return, modifiers: .command)
                ForEach(annotation.tags, id: \.self) { Text($0).cnTextStyle(.meta).foregroundStyle(Palette.neutral800.opacity(0.7)) }
            }
        }
        .padding(CNSpace.s3)
        .frame(width: 220, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(annotation.color.fill))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).strokeBorder(Color.black.opacity(0.08)))
        .cnElevation(.floating)
        .onAppear { focused = true }
        .onKeyPress(.escape) { model.closeSticky(); return .handled }
    }
}

// MARK: - Ink bar (RD5)

struct InkBar: View {
    @Bindable var model: ReaderModel

    var body: some View {
        HStack(spacing: CNSpace.s2) {
            Text("Ink").cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
            ForEach([1.0, 2.0, 4.0], id: \.self) { w in
                Button { model.inkWidth = w } label: {
                    Circle().fill(CNColor.textPrimary).frame(width: 2 + w * 1.5, height: 2 + w * 1.5)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(model.inkWidth == w ? CNColor.accentSubtle : .clear))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(w == 1 ? "Thin" : w == 2 ? "Medium" : "Thick")
                .accessibilityAddTraits(model.inkWidth == w ? .isSelected : [])
            }
            Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 22)
            ForEach(InkColor.allCases) { c in
                Button { model.inkColor = c } label: {
                    Circle().fill(inkSwatch(c)).frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(CNColor.textPrimary, lineWidth: model.inkColor == c ? 2 : 0).padding(-3))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(c.name) ink")
                .accessibilityAddTraits(model.inkColor == c ? .isSelected : [])
            }
            Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 22)
            #if os(macOS)
            Text("Hold Shift for straight lines").cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
            #else
            Text("Two fingers scroll  Shift for straight lines").cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary)
            #endif
        }
        .padding(.horizontal, CNSpace.s3)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).strokeBorder(CNColor.borderDefault))
        .cnElevation(.floating)
    }
}

// MARK: - Filter navigator (RD6)

struct FilterNavigator: View {
    let model: ReaderModel

    var body: some View {
        let list = model.visibleAnnotations
        let index = model.focusedIndexInVisible
        HStack(spacing: CNSpace.s2) {
            round("chevron.left", "Previous annotation") { model.step(-1) }
            VStack(spacing: 0) {
                Text(index.map { "\($0 + 1) of \(list.count)" } ?? "\(list.count) match\(list.count == 1 ? "" : "es")")
                    .cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary).monospacedDigit()
                Text(model.filter.summary).cnTextStyle(.meta).foregroundStyle(CNColor.textSecondary).lineLimit(1)
            }
            .frame(minWidth: 140)
            Button {
                model.showsNotes = true
            } label: {
                Text("Filter").cnTextStyle(.meta).foregroundStyle(Palette.neutral800)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(model.filter.colors.count == 1 ? model.filter.colors.first!.fill : CNColor.bgSubtle))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show filters")
            round("chevron.right", "Next annotation") { model.step(1) }
        }
        .padding(6)
        .background(Capsule().fill(CNColor.bgSurface))
        .overlay(Capsule().strokeBorder(CNColor.borderDefault))
        .cnElevation(.floating)
    }

    private func round(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(CNColor.textPrimary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(CNColor.bgSubtle))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Annotation menu (a tapped highlight, box or drawing, or a quote card in the notes)

/// The codes, to change what it's filed under (and its color), and Remove. Small, like the Selection Menu.
struct AnnotationMenu: View {
    let codes: [Code]
    /// The tag it's filed under now (marked in the row). nil: no codes (drawings).
    let current: String?
    let onCode: (Code) -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if current != nil {
                ForEach(codes) { code in
                    let on = code.tag.caseInsensitiveCompare(current ?? "") == .orderedSame
                    Button { onCode(code) } label: {
                        Text(code.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.black.opacity(0.85))
                            .padding(.horizontal, 9)
                            .frame(minHeight: 24)
                            .background(Capsule().fill(code.color.fill))
                            .overlay(Capsule().strokeBorder(Color.black.opacity(on ? 0.55 : 0), lineWidth: 1.5))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(on ? "Filed under \(code.tag)" : "Change to \(code.tag)")
                    .accessibilityLabel(code.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Rectangle().fill(CNColor.borderDefault).frame(width: 1, height: 28).padding(.horizontal, CNSpace.s1)
            }
            Button(role: .destructive, action: onRemove) {
                VStack(spacing: 2) {
                    Image(systemName: "trash").font(.system(size: 15, weight: .medium))
                    Text("Remove").cnTextStyle(.meta)
                }
                .foregroundStyle(CNColor.errorText)
                .padding(.horizontal, 7)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Remove")
        }
        .padding(.horizontal, CNSpace.s3)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).strokeBorder(CNColor.borderDefault))
        .cnElevation(.floating)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Annotation menu")
    }
}
