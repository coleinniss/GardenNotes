//  ZoteroImportView.swift
//  File › Import from Zotero… (Mac): pick papers from the Zotero app on this Mac. Each becomes a note with the PDF,
//  its APA reference, and Zotero's annotations in the reader. File › Sync with Zotero refreshes them.

#if os(macOS)
import SwiftUI
import CaptionNotesUI

struct ZoteroImportView: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable { case loading, failed(ZoteroError), ready, importing }
    @State private var phase: Phase = .loading
    @State private var papers: [ZoteroPaper] = []
    @State private var selected: Set<ZoteroPaper.ID> = []
    @State private var query = ""
    @State private var imported: Set<String> = []
    /// "Add to tags": Garden tags every imported paper is filed under. Starts with the tag open in the sidebar.
    @State private var addTags: [String] = []
    @State private var tagDraft = ""

    /// Words and #tags (see ZoteroPicker).
    private var shown: [ZoteroPaper] { ZoteroPicker.filter(papers, query) }
    /// The ones in view that can still be imported.
    private var choosable: [ZoteroPaper] { shown.filter { !imported.contains($0.attachmentKey) } }
    private var activeTags: Set<String> { Set(ZoteroPicker.parse(query).tags) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            if phase == .ready || phase == .importing, !papers.isEmpty {
                addToTags.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10)
                Divider()
            }
            footer
        }
        .frame(width: 620, height: 560)
        .background(CNColor.bgSurface)
        .task {
            if case .tag(let tag) = router.filter { addTags = [tag] }
            await load()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Import from Zotero").font(.system(size: 17, weight: .semibold)).foregroundStyle(CNColor.textPrimary)
            Text("Each paper becomes a note with its PDF, its reference, and the highlights and notes you made in Zotero. Sync with Zotero later to bring in new annotations.")
                .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Reading your Zotero library…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let error):
            VStack(spacing: 12) {
                Image(systemName: error == .notAllowed ? "lock" : "books.vertical")
                    .font(.system(size: 28)).foregroundStyle(CNColor.textTertiary)
                Text(error.localizedDescription)
                    .font(.system(size: 13)).foregroundStyle(CNColor.textPrimary)
                    .multilineTextAlignment(.center).frame(maxWidth: 420)
                HStack {
                    if error == .notRunning {
                        Button("Open Zotero") { openZotero() }
                    }
                    Button("Try Again") { Task { await load() } }.keyboardShortcut(.defaultAction)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        case .ready, .importing:
            if papers.isEmpty {
                Text("Your Zotero library has no PDFs yet.")
                    .font(.system(size: 13)).foregroundStyle(CNColor.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Search title, author, year or #tag", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal, 20).padding(.top, 12)
                    tagBar.padding(.horizontal, 20).padding(.vertical, 8)
                    selectBar.padding(.horizontal, 20).padding(.bottom, 4)
                    List {
                        ForEach(shown) { paper in row(paper) }
                        if shown.isEmpty {
                            Text("No papers match.").font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
                        }
                    }
                    .listStyle(.inset)
                }
            }
        }
    }

    /// While a #tag is being typed, matching tags to finish it with; otherwise the library's tags to filter by.
    @ViewBuilder private var tagBar: some View {
        let suggestions = ZoteroPicker.suggestions(for: query, in: papers)
        let tags = suggestions.isEmpty ? ZoteroPicker.allTags(papers).map(\.tag) : suggestions
        if !tags.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        let on = activeTags.contains(tag)
                        Button {
                            if suggestions.isEmpty {
                                query = ZoteroPicker.toggling(tag, in: query)
                            } else {
                                // Finish the #tag being typed.
                                var parts = query.split(whereSeparator: \.isWhitespace).map(String.init)
                                parts.removeLast()
                                query = (parts + [tag]).joined(separator: " ") + " "
                            }
                        } label: {
                            Text(tag).font(.system(size: 12, weight: .medium))
                                .foregroundStyle(on ? CNColor.textOnAccent : CNColor.accentText)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(on ? CNColor.accentDefault : CNColor.accentSubtle))
                        }
                        .buttonStyle(.plain)
                        .help(on ? "Stop filtering by \(tag)" : "Show papers tagged \(tag) in Zotero")
                    }
                }
            }
        }
    }

    /// Garden tags to file every imported paper under: chosen ones (× to remove), and a field to add more,
    /// with the library's matching tags suggested while typing.
    private var addToTags: some View {
        let typed = tagDraft.trimmingCharacters(in: .whitespaces).lowercased()
        let bare = typed.hasPrefix("#") ? String(typed.dropFirst()) : typed
        let matches = bare.isEmpty ? [] : store.allTags
            .filter { $0.dropFirst().lowercased().hasPrefix(bare) && !addTags.contains($0) }.prefix(5)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Add to tags").font(.system(size: 12, weight: .medium)).foregroundStyle(CNColor.textSecondary)
                ForEach(addTags, id: \.self) { tag in
                    Button { addTags.removeAll { $0 == tag } } label: {
                        HStack(spacing: 4) {
                            Text(tag)
                            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(CNColor.accentText)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(CNColor.accentSubtle))
                    }
                    .buttonStyle(.plain)
                    .help("Don't add \(tag)")
                }
                TextField(addTags.isEmpty ? "#tag to file these papers under" : "Add another", text: $tagDraft)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    .onSubmit { addTag(matches.first ?? tagDraft) }
            }
            if !matches.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(matches), id: \.self) { tag in
                        Button(tag) { addTag(tag) }.buttonStyle(.link).font(.system(size: 12))
                    }
                }
                .padding(.leading, 84)
            }
        }
    }

    private func addTag(_ text: String) {
        guard let tag = ZoteroPicker.gardenTag(text), !addTags.contains(tag) else { tagDraft = ""; return }
        addTags.append(tag)
        tagDraft = ""
    }

    /// Select everything in view at once, or let go of the selection.
    private var selectBar: some View {
        HStack(spacing: 12) {
            let allIn = !choosable.isEmpty && choosable.allSatisfy { selected.contains($0.id) }
            Button(allIn ? "Deselect shown" : "Select all shown (\(choosable.count))") {
                if allIn { selected.subtract(choosable.map(\.id)) } else { selected.formUnion(choosable.map(\.id)) }
            }
            .disabled(choosable.isEmpty)
            if !selected.isEmpty {
                Button("Clear selection") { selected.removeAll() }
            }
            Spacer()
        }
        .buttonStyle(.link)
        .font(.system(size: 12))
    }

    /// One paper: click anywhere on it to check or uncheck it (several can be checked).
    private func row(_ paper: ZoteroPaper) -> some View {
        let done = imported.contains(paper.attachmentKey)
        let on = selected.contains(paper.id)
        return Button {
            if on { selected.remove(paper.id) } else { selected.insert(paper.id) }
        } label: {
            rowContent(paper, done: done, on: on)
        }
        .buttonStyle(.plain)
        .disabled(done)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func rowContent(_ paper: ZoteroPaper, done: Bool, on: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle" : on ? "checkmark.square.fill" : "square")
                .font(.system(size: 15))
                .foregroundStyle(done ? CNColor.textTertiary : on ? CNColor.accentDefault : CNColor.textSecondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(paper.title).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(done ? CNColor.textTertiary : CNColor.textPrimary).lineLimit(2)
                Text([paper.authors, paper.year].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.system(size: 11)).foregroundStyle(CNColor.textSecondary).lineLimit(1)
                if !paper.tags.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(paper.tags.prefix(5), id: \.self) { tag in
                            Text(tag).font(.system(size: 11)).foregroundStyle(CNColor.accentText)
                        }
                        if paper.tags.count > 5 {
                            Text("+\(paper.tags.count - 5)").font(.system(size: 11)).foregroundStyle(CNColor.textTertiary)
                        }
                    }
                    .lineLimit(1)
                }
            }
            Spacer()
            if done {
                Text("Imported").font(.system(size: 11, weight: .medium)).foregroundStyle(CNColor.textTertiary)
            } else if paper.annotationCount > 0 {
                Text("\(paper.annotationCount) annotation\(paper.annotationCount == 1 ? "" : "s")")
                    .font(.system(size: 11)).foregroundStyle(CNColor.textSecondary).monospacedDigit()
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack {
            if phase == .ready, !papers.isEmpty {
                Text(selected.isEmpty ? "\(papers.count) PDFs in Zotero" : "\(selected.count) selected")
                    .font(.system(size: 12)).foregroundStyle(CNColor.textSecondary)
            }
            if phase == .importing { ProgressView().controlSize(.small); Text("Importing…").font(.system(size: 12)) }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button(selected.count > 1 ? "Import \(selected.count) Papers" : "Import") { Task { await importSelected() } }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty || phase != .ready)
        }
        .padding(16)
    }

    private func load() async {
        phase = .loading
        imported = ZoteroSync.importedKeys(in: store)
        do {
            papers = try await ZoteroLocal.papers()
            phase = .ready
        } catch let e as ZoteroError {
            phase = .failed(e)
        } catch {
            phase = .failed(.unexpected(0))
        }
    }

    private func importSelected() async {
        // A tag still being typed counts too (no need to press Return first).
        if !tagDraft.trimmingCharacters(in: .whitespaces).isEmpty { addTag(tagDraft) }
        let chosen = papers.filter { selected.contains($0.id) && !imported.contains($0.attachmentKey) }
        guard !chosen.isEmpty else { return }
        phase = .importing
        do {
            let ids = try await ZoteroSync.importPapers(chosen, into: store, addingTags: addTags)
            dismiss()
            if ids.count == 1, let id = ids.first { router.open(id, store: store) }
            else if let first = addTags.first { router.filter = .tag(first) } else { router.filter = .pdfs }
            router.showToast(Toast(.success, ids.count == 1 ? "Imported from Zotero" : "Imported \(ids.count) papers from Zotero"))
        } catch {
            phase = .ready
            router.showToast(Toast(.error, (error as? LocalizedError)?.errorDescription ?? "Couldn’t import from Zotero"))
        }
    }

    private func openZotero() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/Zotero.app"), configuration: .init()) { _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                await load()
            }
        }
    }
}

extension Router {
    /// File › Sync with Zotero.
    func syncZotero(store: NoteStore, quiet: Bool = false) {
        Task { @MainActor in
            do {
                let s = try await ZoteroSync.syncAll(in: store)
                guard !quiet else { return }
                if s.papers == 0 {
                    showToast(Toast(.success, "No Zotero papers yet. Use File › Import from Zotero…"))
                } else {
                    var parts: [String] = []
                    if s.added > 0 { parts.append("\(s.added) new") }
                    if s.removed > 0 { parts.append("\(s.removed) removed") }
                    showToast(Toast(.success, parts.isEmpty ? "Zotero is up to date" : "Synced with Zotero: " + parts.joined(separator: ", ")))
                }
            } catch {
                if !quiet { showToast(Toast(.error, (error as? LocalizedError)?.errorDescription ?? "Couldn’t sync with Zotero")) }
            }
        }
    }
}
#endif
