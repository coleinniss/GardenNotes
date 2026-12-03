//  Sidebar.swift
//  Figma "Sidebar": Notes title, fixed rows, SHARED spaces, TAGS tree (nested tags indent 20pt per level).

import SwiftUI
import CaptionNotesUI

struct Sidebar: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @AppStorage("sidebar.notesOpen") private var notesOpen = true
    @AppStorage("sidebar.tagsOpen") private var tagsOpen = true
    /// Parent tags that are folded, one per line ("#class").
    @AppStorage("sidebar.closedTags") private var closedTagsText = ""
    /// Long tag groups opened past their first few tags ("Show more"), lowercased, one per line.
    @AppStorage("sidebar.expandedTagGroups") private var expandedGroupsText = ""
    /// The row a dragged note is over.
    @State private var dropTarget: LibraryFilter?

    /// Under "Notes" (All notes): the smart lists.
    static let noteLists: [LibraryFilter] = [.today, .untagged, .todos, .liveSessions, .pdfs, .annotations]

    /// Untagged only appears while some note has no tag (or while it's open, so tagging the last one
    /// doesn't pull the list out from under you).
    private func isShown(_ filter: LibraryFilter) -> Bool {
        filter != .untagged || store.count(.untagged) > 0 || router.filter == .untagged
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    header

                    if DemoMode.isOn {
                        Text("Demo notes · nothing is saved")
                            .cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                            .padding([.horizontal, .bottom], CNSpace.s2)
                    }

                    gardenRow

                    // "Notes" is All notes, and folds open to show the lists inside it.
                    disclosureRow(.all, title: "Notes", isOpen: $notesOpen)
                    if notesOpen {
                        ForEach(Self.noteLists.filter(isShown), id: \.self) { row($0, indent: 1) }
                    }

                    if !store.spaces.isEmpty {
                        sectionTitle("SHARED")
                        ForEach(store.spaces, id: \.self) { row(.space($0)) }
                    }

                    let tags = store.allTags
                    if !tags.isEmpty {
                        sectionHeader("Tags", isOpen: $tagsOpen)
                        if tagsOpen {
                            ForEach(TagTree.items(visibleTags(tags), expanded: expandedGroups, keep: openTag), id: \.self) { item in
                                switch item {
                                case .tag(let tag):
                                    let depth = tag.filter { $0 == "/" }.count
                                    Group {
                                        if hasChildren(tag, in: tags) {
                                            disclosureRow(.tag(tag), indent: depth, isOpen: tagOpenBinding(tag))
                                        } else {
                                            row(.tag(tag), indent: depth)
                                        }
                                    }
                                    .id(LibraryFilter.tag(tag))
                                case .more(let parent, let hidden):
                                    moreRow("Show \(hidden) more", parent: parent, open: true)
                                case .less(let parent):
                                    moreRow("Show less", parent: parent, open: false)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, CNSpace.s3)
                .padding(.vertical, 14)
                .cnAnimation(CNMotion.standard(), value: notesOpen)
                .cnAnimation(CNMotion.standard(), value: tagsOpen)
                .cnAnimation(CNMotion.standard(), value: closedTagsText)
                .cnAnimation(CNMotion.standard(), value: expandedGroupsText)
            }
            // A tag opened from elsewhere (e.g. after importing papers into it) is brought into view: the Tags
            // section and its parent tags open, and the list scrolls to it.
            .onChange(of: router.filter) { _, filter in
                guard case .tag(let tag) = filter else { return }
                tagsOpen = true
                let t = tag.lowercased()
                let parentsClosed = closedTags.filter { t.hasPrefix($0 + "/") }
                if !parentsClosed.isEmpty {
                    closedTagsText = closedTags.subtracting(parentsClosed).sorted().joined(separator: "\n")
                }
                DispatchQueue.main.async {
                    withAnimation(CNMotion.standard()) { proxy.scrollTo(LibraryFilter.tag(tag), anchor: .center) }
                }
            }
            }
            footer
        }
        .background(CNColor.bgSubtle)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var header: some View {
        HStack(spacing: CNSpace.s1) {
            Text("Garden").cnTextStyle(.h3).foregroundStyle(CNColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            ToolbarButton("New note", symbol: "square.and.pencil") {
                router.newNote(in: store)
            }
        }
        .padding(.leading, 10)
        .padding(.bottom, CNSpace.s2)
    }

    /// Knowledge garden: every tagged passage, planted by tag.
    private var gardenRow: some View {
        Button { router.showGarden() } label: {
            NavRow("Knowledge garden", symbol: "leaf", count: nil,
                   isSelected: router.showsGarden && !router.isSearching)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Knowledge garden")
        .padding(.bottom, CNSpace.s1)
    }

    /// Pinned to the bottom: Trash, then Search and Settings.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Rectangle().fill(CNColor.borderDefault).frame(height: 1).padding(.bottom, CNSpace.s2)
            row(.trash)
                .contextMenu {
                    Button("Empty Trash…", systemImage: "trash.slash", role: .destructive) { router.emptyTrash(in: store) }
                        .disabled(store.count(.trash) == 0)
                }
            HStack(spacing: CNSpace.s1) {
                Button { router.startSearch() } label: {
                    HStack(spacing: CNSpace.s2) {
                        Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium))
                        Text("Search").cnTextStyle(.callout)
                        Spacer()
                        Text("⌘F").cnTextStyle(.footnote).foregroundStyle(CNColor.textTertiary)
                    }
                    .foregroundStyle(router.isSearching ? CNColor.accentText : CNColor.textSecondary)
                    .padding(.horizontal, 10).frame(minHeight: CNSpace.minTarget)
                    .background(RoundedRectangle(cornerRadius: CNRadius.md)
                        .fill(router.isSearching ? CNColor.accentSubtle : CNColor.bgSurface.opacity(0.6)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search")
                .help("Search Notes (⌘F)")
                #if os(macOS)
                SettingsLink {
                    Image(systemName: "gearshape").font(.system(size: 17, weight: .medium))
                        .foregroundStyle(CNColor.textSecondary)
                        .frame(width: CNSpace.minTarget, height: CNSpace.minTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
                .help("Settings (⌘,)")
                #else
                ToolbarButton("Settings", symbol: "gearshape") { router.showsSettings = true }
                #endif
            }
        }
        .padding(.horizontal, CNSpace.s3)
        .padding(.bottom, CNSpace.s3)
        .background(CNColor.bgSubtle)
    }

    // MARK: Folding

    private var closedTags: Set<String> { Set(closedTagsText.split(separator: "\n").map(String.init)) }

    private func tagOpenBinding(_ tag: String) -> Binding<Bool> {
        Binding(get: { !closedTags.contains(tag.lowercased()) }, set: { open in
            var set = closedTags
            if open { set.remove(tag.lowercased()) } else { set.insert(tag.lowercased()) }
            closedTagsText = set.sorted().joined(separator: "\n")
        })
    }

    private func hasChildren(_ tag: String, in tags: [String]) -> Bool {
        let prefix = tag.lowercased() + "/"
        return tags.contains { $0.lowercased().hasPrefix(prefix) }
    }

    /// Tags whose parents are all open.
    /// Nested tags step in less than other rows, so deep tag names keep room.
    static let tagIndent: CGFloat = 14

    private var expandedGroups: Set<String> { Set(expandedGroupsText.split(separator: "\n").map(String.init)) }
    private var openTag: String? { if case .tag(let t) = router.filter { t } else { nil } }

    /// "Show 14 more" / "Show less" under a long tag group, lined up with the group's tags.
    private func moreRow(_ title: String, parent: String, open: Bool) -> some View {
        Button {
            var set = expandedGroups
            if open { set.insert(parent) } else { set.remove(parent) }
            withAnimation(CNMotion.standard()) { expandedGroupsText = set.sorted().joined(separator: "\n") }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: open ? "chevron.down" : "chevron.up")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 20)
                Text(title).cnTextStyle(.footnote)
                Spacer(minLength: 0)
            }
            .foregroundStyle(CNColor.accentText)
            .padding(.leading, 10 + CGFloat(parent.filter { $0 == "/" }.count + 1) * Self.tagIndent)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open ? "\(title) tags under \(TagParser.leafName(parent))" : "Show fewer tags under \(TagParser.leafName(parent))")
    }

    private func visibleTags(_ tags: [String]) -> [String] {
        let closed = closedTags
        guard !closed.isEmpty else { return tags }
        return tags.filter { tag in
            let t = tag.lowercased()
            return !closed.contains { t.hasPrefix($0 + "/") }
        }
    }

    /// A row that also folds what's under it: tap the row to open the list, the chevron to fold.
    private func disclosureRow(_ filter: LibraryFilter, title: String? = nil, indent: Int = 0,
                               isOpen: Binding<Bool>) -> some View {
        HStack(spacing: 0) {
            row(filter, indent: indent, title: title)
            chevron(isOpen: isOpen, name: title ?? filter.accessibilityTitle)
        }
    }

    /// "Tags" heading that folds the tag tree.
    private func sectionHeader(_ title: String, isOpen: Binding<Bool>) -> some View {
        Button { isOpen.wrappedValue.toggle() } label: {
            HStack {
                Text(title.uppercased()).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CNColor.textTertiary)
                    .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                    .frame(width: 28)
            }
            .padding(.leading, 10).padding(.top, CNSpace.s3).padding(.bottom, 2)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOpen.wrappedValue ? "Expanded" : "Collapsed")
        .accessibilityHint(isOpen.wrappedValue ? "Collapses the list" : "Expands the list")
        .accessibilityAddTraits(.isHeader)
    }

    private func chevron(isOpen: Binding<Bool>, name: String) -> some View {
        Button { isOpen.wrappedValue.toggle() } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CNColor.textTertiary)
                .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                .frame(width: 28, height: CNSpace.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOpen.wrappedValue ? "Collapse \(name)" : "Expand \(name)")
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary)
            .padding(.horizontal, 10).padding(.top, CNSpace.s3).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ filter: LibraryFilter, indent: Int = 0, title customTitle: String? = nil) -> some View {
        let isSelected = router.filter == filter && !router.isSearching && !router.showsGarden
        let tag: String? = if case .tag(let t) = filter { t } else { nil }
        // Tags show their name next to the # icon ("class", not "#class"); nested tags show the leaf ("bio").
        let title = customTitle ?? tag.map(TagParser.leafName) ?? filter.title
        return Button {
            router.isSearching = false
            router.showsGarden = false
            if router.filter == filter { router.closeNote() } else { router.filter = filter }
        } label: {
            NavRow(title, symbol: filter.symbol, count: store.count(filter), isSelected: isSelected,
                   indent: indent, indentStep: tag == nil ? 20 : Self.tagIndent, iconTint: tag.flatMap { store.color(for: $0)?.color })
        }
        .buttonStyle(.plain)
        .overlay {
            if dropTarget == filter {
                RoundedRectangle(cornerRadius: CNRadius.md).strokeBorder(CNColor.borderFocus, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: CNRadius.md).fill(CNColor.accentSubtle.opacity(0.5)))
                    .allowsHitTesting(false)
            }
        }
        .modifier(NoteDropTarget(filter: filter, enabled: router.canMove(to: filter), target: $dropTarget))
        .contextMenu {
            if let tag { TagColorMenu(tag: tag) }
            if case .space(let space) = filter {
                Button("Manage Sharing…", systemImage: "person.2") { router.managingSharing = ManagedSpace(space: space) }
            }
        }
        .accessibilityLabel(filter.accessibilityTitle)
    }
}

/// Color picker for a tag (context menu on the sidebar row). Nested tags inherit their parent's color.
struct TagColorMenu: View {
    let tag: String
    @Environment(NoteStore.self) private var store

    var body: some View {
        Picker("Tag Color", selection: Binding(
            get: { store.ownColor(for: tag) },
            set: { store.setColor($0, for: tag) }
        )) {
            Label(inheritedLabel, systemImage: "circle.dashed").tag(TagColor?.none)
            ForEach(TagColor.allCases) { color in
                Label {
                    Text(color.name)
                } icon: {
                    Image(systemName: "circle.fill").symbolRenderingMode(.palette).foregroundStyle(color.color)
                }
                .tag(TagColor?.some(color))
            }
        }
        .pickerStyle(.inline)
    }

    private var inheritedLabel: String {
        guard tag.contains("/") else { return "No Color" }
        let parent = String(tag[..<tag.lastIndex(of: "/")!])
        return store.color(for: parent).map { "Same as \(parent.dropFirst()) (\($0.name))" } ?? "No Color"
    }
}

/// Sidebar rows that accept a dragged note (Notes, tags, shared spaces, Trash).
private struct NoteDropTarget: ViewModifier {
    let filter: LibraryFilter
    let enabled: Bool
    @Binding var target: LibraryFilter?
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: String.self) { items, _ in
                defer { router.draggedNoteID = nil; target = nil }
                // Only notes dragged from a list in this window; their payload is their link.
                guard let id = router.draggedNoteID, let note = store.note(id),
                      items.contains("[[\(note.displayTitle)]]") else { return false }
                return router.move(id, to: filter, in: store)
            } isTargeted: { over in
                if over { target = filter } else if target == filter { target = nil }
            }
        } else {
            content
        }
    }
}
