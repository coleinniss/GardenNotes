//  AccessoryBar.swift
//  N1 floating toolbar (iPad + Mac): Aa · H1 · B · # · ☑ · link · PDF · camera · mic ··· hide.
//  N4: when hidden it collapses to a "Tools" pill. Aa opens the full tool row (N3).

import SwiftUI
import CaptionNotesUI

enum EditorTool: Hashable {
    case heading(Int?), bold, italic, tag, checklist, link, table, pdf, image, captions
    /// N3 All tools panel.
    case underline, strikethrough, highlight, code, webLink, bulletList, numberedList, quote, date
    /// Keyboard-only (menu commands): check off the current line, show or hide this toolbar.
    case toggleCheckbox, toggleToolbar
    /// ⌘Z / ⇧⌘Z: step back or forward through the note's edit history (EditHistory.swift).
    case undo, redo
}

struct AccessoryBar: View {
    @Binding var isHidden: Bool
    @Binding var showsAllTools: Bool
    let headingLevel: Int?
    let onTool: (EditorTool) -> Void
    /// The bar stays faint, so the note shows through, until it's pressed or the pointer is over it.
    @State private var awake = false
    @State private var hovering = false
    @State private var sleepTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var faint: Bool { !(awake || hovering || showsAllTools || reduceTransparency) }

    /// Pressed: fully there, then faint again after a few quiet seconds.
    private func wake() {
        awake = true
        sleepTask?.cancel()
        sleepTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            awake = false
        }
    }

    var body: some View {
        Group {
            if isHidden {
                toolsPill
            } else {
                VStack(spacing: CNSpace.s2) {
                    if showsAllTools {
                        AllToolsPanel(headingLevel: headingLevel, onTool: onTool, onClose: { showsAllTools = false })
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    bar
                }
            }
        }
        .cnAnimation(CNMotion.emphasized(), value: isHidden)
        .cnAnimation(CNMotion.emphasized(), value: showsAllTools)
    }

    private var bar: some View {
        HStack(spacing: 2) {
            Button { showsAllTools.toggle() } label: {
                Image(systemName: "textformat").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(CNColor.textInverse)
                    .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
                    .background(RoundedRectangle(cornerRadius: CNRadius.md, style: .continuous).fill(CNColor.bgInverse))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showsAllTools ? "Hide all tools" : "All tools")

            ToolbarButton("Heading 1", glyph: "H1", isActive: headingLevel == 1) { onTool(.heading(1)) }
            ToolbarButton("Bold", glyph: "B") { onTool(.bold) }
            ToolbarButton("Add tag", glyph: "#") { onTool(.tag) }
            ToolbarButton("Checkbox", symbol: "checkmark.square") { onTool(.checklist) }
            ToolbarButton("Link a note", symbol: "link") { onTool(.link) }
            ToolbarButton("Add PDF", symbol: "doc.badge.plus") { onTool(.pdf) }
            ToolbarButton("Add image", symbol: "camera") { onTool(.image) }
            ToolbarButton("Start live captions", symbol: "mic") { onTool(.captions) }
                .foregroundStyle(CNColor.errorSolid)
            Spacer(minLength: CNSpace.s2)
            ToolbarButton("Hide toolbar", symbol: "chevron.down") { isHidden = true; showsAllTools = false }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .frame(maxWidth: 720)
        .cnCard(radius: 16)
        .cnElevation(.floating)
        .opacity(faint ? 0.4 : 1)
        .onHover { hovering = $0 }
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in if !awake { wake() } }.onEnded { _ in wake() })
        .cnAnimation(CNMotion.standard(), value: faint)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var toolsPill: some View {
        Button { isHidden = false } label: {
            HStack(spacing: 6) {
                Image(systemName: "textformat").font(.system(size: 15, weight: .semibold))
                Text("Tools").cnTextStyle(.labelSmall)
            }
            .foregroundStyle(CNColor.textPrimary)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Capsule().fill(CNColor.bgSurface))
            .overlay(Capsule().strokeBorder(CNColor.borderDefault))
            .cnElevation(.floating)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show formatting tools")
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}

/// N3 All tools panel: every formatting and insert tool in a dark 6-column grid above the bar.
/// Header: undo, redo, close (chevron) and ABC (back to typing).
struct AllToolsPanel: View {
    let headingLevel: Int?
    let onTool: (EditorTool) -> Void
    let onClose: () -> Void

    private struct Tool: Identifiable {
        var id: String { name }
        let name: String
        var glyph: String? = nil
        var symbol: String? = nil
        var tool: EditorTool?
        var accent = false
    }

    private var tools: [Tool] {
        [
            Tool(name: "Add image", symbol: "camera", tool: .image),
            Tool(name: "Drawing", symbol: "pencil", tool: nil),
            Tool(name: "Table", symbol: "tablecells", tool: .table),
            Tool(name: "Today’s date", symbol: "calendar", tool: .date),
            Tool(name: "Start live captions", symbol: "mic", tool: .captions, accent: true),
            Tool(name: "Add PDF", symbol: "doc", tool: .pdf),
            Tool(name: "Heading 1", glyph: "H1", tool: .heading(1)),
            Tool(name: "Heading 2", glyph: "H2", tool: .heading(2)),
            Tool(name: "Heading 3", glyph: "H3", tool: .heading(3)),
            Tool(name: "Heading 4", glyph: "H4", tool: .heading(4)),
            Tool(name: "Bold", glyph: "B", tool: .bold),
            Tool(name: "Italic", glyph: "I", tool: .italic),
            Tool(name: "Underline", glyph: "U", tool: .underline),
            Tool(name: "Strikethrough", glyph: "S", tool: .strikethrough),
            Tool(name: "Highlight", symbol: "highlighter", tool: .highlight),
            Tool(name: "Code", symbol: "chevron.left.forwardslash.chevron.right", tool: .code),
            Tool(name: "Web link", symbol: "link", tool: .webLink),
            Tool(name: "Tag", glyph: "#", tool: .tag),
            Tool(name: "Bulleted list", symbol: "list.bullet", tool: .bulletList),
            Tool(name: "Numbered list", glyph: "1.", tool: .numberedList),
            Tool(name: "Checkbox", symbol: "checkmark.square", tool: .checklist),
            Tool(name: "Quote", symbol: "quote.opening", tool: .quote),
            Tool(name: "Link a note", glyph: "[[ ]]", tool: .link),
        ]
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

    var body: some View {
        VStack(spacing: CNSpace.s3) {
            HStack(spacing: CNSpace.s2) {
                headerButton("Undo", symbol: "arrow.uturn.backward") { onTool(.undo) }
                headerButton("Redo", symbol: "arrow.uturn.forward") { onTool(.redo) }
                Spacer()
                headerButton("Close tools", symbol: "chevron.down", action: onClose)
                Spacer()
                Button(action: onClose) {
                    Text("ABC").font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: CNSpace.minTarget, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to typing")
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(tools) { t in cell(t) }
            }
        }
        .padding(CNSpace.s3)
        .frame(maxWidth: 720)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(white: 0.17)))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("All tools")
    }

    private func headerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: CNSpace.minTarget, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func cell(_ t: Tool) -> some View {
        let active: Bool = { if case .heading(let l)? = t.tool { return l == headingLevel }; return false }()
        return Button { if let tool = t.tool { onTool(tool) } } label: {
            Group {
                if let glyph = t.glyph {
                    Text(glyph).font(.system(size: 16, weight: .semibold, design: .rounded))
                        .italic(t.glyph == "I").underline(t.glyph == "U").strikethrough(t.glyph == "S")
                } else if let symbol = t.symbol {
                    Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                }
            }
            .foregroundStyle(t.tool == nil ? Color.white.opacity(0.3) : .white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(t.accent ? Color.black : active ? Color.white.opacity(0.28) : Color.white.opacity(0.14)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(t.tool == nil)
        .help(t.tool == nil ? "\(t.name)  coming soon" : t.name)
        .accessibilityLabel(t.name)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
