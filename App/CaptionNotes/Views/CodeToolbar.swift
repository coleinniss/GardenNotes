//  CodeToolbar.swift
//  The live redesign, step 3: after highlighting caption words (or a line), a small toolbar floats just under
//  them with the codebook's codes. Picking one codes the highlight; ✕ or Esc lets go of it.

import SwiftUI
import CaptionNotesUI

struct CodeToolbar: View {
    let codebook: Codebook
    /// What's highlighted, quoted at the top so it's clear what the code will apply to.
    let words: String
    let onCode: (Code) -> Void
    let onClose: () -> Void
    /// Opens the codebook editor (step 5).
    var onEdit: (() -> Void)? = nil

    var body: some View {
        // One slim, see-through row: the captions below stay readable through it.
        HStack(spacing: 4) {
            FlowRow(spacing: 4) {
                ForEach(codebook.codes) { code in
                    Button { onCode(code) } label: {
                        Text(code.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.black.opacity(0.85))
                            .padding(.horizontal, 9)
                            .frame(minHeight: 24)
                            .background(Capsule().fill(code.color.fill.opacity(0.75)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Code “\(words)” as \(code.tag)")
                    .accessibilityLabel("Code as \(code.name)")
                }
            }
            if let onEdit {
                Button(action: onEdit) {
                    Image(systemName: "book.closed").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CNColor.textSecondary)
                        .frame(width: 22, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Edit codebooks")
                .accessibilityLabel("Edit codebooks")
            }
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CNColor.textSecondary)
                    .frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Let go of the highlight (Esc)")
            .accessibilityLabel("Close")
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).fill(CNColor.bgSurface.opacity(0.35)))
        .background(.ultraThinMaterial.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(CNColor.borderDefault.opacity(0.6)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Codes for “\(words)”")
    }
}
