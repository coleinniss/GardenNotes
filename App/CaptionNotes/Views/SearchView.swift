//  SearchView.swift
//  B4 Search: focused search field, tag filter chips, results grouped by type (NOTES · n).
//  Captions and highlights groups arrive with live sessions and the PDF reader.

import SwiftUI
import CaptionNotesUI

struct SearchView: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var tagFilter: Set<String> = []
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let results = query.isEmpty && tagFilter.isEmpty ? [] : store.notes(in: .all, matching: query, tags: tagFilter)
        ScrollView {
            ReadingColumn {
                VStack(alignment: .leading, spacing: CNSpace.s3) {
                    searchField
                    tagChips
                    if !results.isEmpty {
                        Text("NOTES  \(results.count)").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                            .accessibilityAddTraits(.isHeader)
                        NoteList(notes: results)
                    } else if !query.isEmpty || !tagFilter.isEmpty {
                        Text("No notes match. Try fewer words or remove a tag.")
                            .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                            .padding(.top, CNSpace.s2)
                    }
                }
                .padding(.top, Layout.columnTop)
                .padding(.bottom, CNSpace.s12)
            }
        }
        .onAppear { fieldFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: CNSpace.s2) {
            Image(systemName: "magnifyingglass").foregroundStyle(CNColor.textSecondary).accessibilityHidden(true)
            TextField("Search notes", text: $query)
                .textFieldStyle(.plain)
                .cnTextStyle(.callout)
                .foregroundStyle(CNColor.textPrimary)
                .focused($fieldFocused)
                .onSubmit { if let first = store.notes(in: .all, matching: query, tags: tagFilter).first { router.open(first.id, store: store) } }
                .onKeyPress(.escape) { router.isSearching = false; return .handled }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(CNColor.textTertiary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, CNSpace.s3)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CNColor.bgSunken))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(fieldFocused ? CNColor.borderFocus : .clear, lineWidth: 2))
    }

    private var tagChips: some View {
        let topTags = store.allTags.filter { !$0.contains("/") || tagFilter.contains($0) }.prefix(6)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(topTags), id: \.self) { tag in
                    let on = tagFilter.contains(tag)
                    TagChip(tag, variant: on ? .selected : .normal) {
                        if on { tagFilter.remove(tag) } else { tagFilter.insert(tag) }
                    }
                }
            }
        }
    }
}
