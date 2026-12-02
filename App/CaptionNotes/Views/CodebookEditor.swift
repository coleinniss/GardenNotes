//  CodebookEditor.swift
//  The live redesign, step 5: make your own codebooks. "Six colors" is built in; New makes a preset from a copy
//  of the one you're looking at, and its codes can be renamed, re-tagged, recolored, added and removed.
//  The preset chosen here is the one the live code toolbar shows.

import SwiftUI
import CaptionNotesUI

struct CodebookEditor: View {
    @Binding var library: CodebookLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var presetName = ""

    private var book: Codebook { library.selected }
    private var builtIn: Bool { CodebookLibrary.isBuiltIn(book) }

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s4) {
            HStack {
                Text("Codebooks").font(.system(size: 18, weight: .semibold, design: .rounded))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }

            // Which preset, plus New / Delete.
            HStack(spacing: CNSpace.s2) {
                Picker("Preset", selection: $library.selectedName) {
                    ForEach(library.all) { Text($0.name).tag($0.name) }
                }
                .labelsHidden().fixedSize()
                Button { library.addPreset(from: book); presetName = library.selectedName } label: {
                    Label("New from this", systemImage: "plus")
                }
                .help("A new preset starting as a copy of “\(book.name)”")
                Spacer()
                if !builtIn {
                    Button(role: .destructive) { library.deletePreset(book.name) } label: {
                        Label("Delete preset", systemImage: "trash")
                    }
                }
            }

            if builtIn {
                Text("“Six colors” is built in. Choose New from this to make a copy you can change.")
                    .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
            } else {
                HStack(spacing: CNSpace.s2) {
                    Text("Name").font(.system(size: 12, weight: .medium)).foregroundStyle(CNColor.textSecondary)
                    TextField("Preset name", text: $presetName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { library.renamePreset(book.name, to: presetName); presetName = library.selectedName }
                }
            }

            // The codes.
            ScrollView {
                VStack(spacing: CNSpace.s2) {
                    ForEach(Array(book.codes.enumerated()), id: \.offset) { i, code in
                        CodeRow(code: code, editable: !builtIn,
                                onChange: { new in library.updateCodes(of: book.name) { if i < $0.count { $0[i] = new } } },
                                onDelete: { library.updateCodes(of: book.name) { if i < $0.count { $0.remove(at: i) } } })
                    }
                }
            }
            if !builtIn {
                Button {
                    library.updateCodes(of: book.name) { $0.append(CodebookLibrary.newCode(in: $0)) }
                } label: { Label("Add code", systemImage: "plus.circle") }
            }
        }
        .padding(CNSpace.s5)
        .frame(minWidth: 520, minHeight: 460)
        .onAppear { presetName = library.selectedName }
        .onChange(of: library.selectedName) { presetName = library.selectedName }
    }
}

/// One code: its color, name and #tag. Built-in codes are shown but not editable.
private struct CodeRow: View {
    let code: Code
    let editable: Bool
    let onChange: (Code) -> Void
    let onDelete: () -> Void
    @State private var name = ""
    @State private var tag = ""

    var body: some View {
        HStack(spacing: CNSpace.s2) {
            Menu {
                ForEach(HighlightColor.allCases) { color in
                    Button(color.name) { var c = code; c.colorName = color.rawValue; onChange(c) }
                }
            } label: {
                Circle().fill(code.color.fill).overlay(Circle().strokeBorder(CNColor.borderStrong))
                    .frame(width: 22, height: 22)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .disabled(!editable)
            .help("Color")

            if editable {
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                    .onChange(of: name) { commit() }
                TextField("#tag", text: $tag).textFieldStyle(.roundedBorder).frame(width: 150)
                    .onChange(of: tag) { commit() }
                Button(role: .destructive, action: onDelete) { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain).foregroundStyle(CNColor.textSecondary)
                    .help("Remove this code")
            } else {
                Text(code.name).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(code.tag).font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
            }
        }
        .onAppear { name = code.name; tag = code.tag }
        .onChange(of: code) { if code.name != name { name = code.name }; if code.tag != tag && code.tag != "#" + tag { tag = code.tag } }
    }

    private func commit() {
        guard editable else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        let t = tag.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
        guard !n.isEmpty, t.count > 1 || (!t.isEmpty && t != "#") else { return }
        let new = Code(name: n, tag: t, color: code.color, symbol: code.symbol)
        if new != code { onChange(new) }
    }
}
