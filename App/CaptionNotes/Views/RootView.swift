//  RootView.swift
//  Sidebar + one centered 760pt column (Figma page 14). Sidebar is 280pt on iPad, 240pt on Mac.

import SwiftUI
import CaptionNotesUI

struct RootView: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    /// True when the sidebar was closed because the window got narrow (not by the user),
    /// so it comes back when the window is widened again.
    @State private var sidebarAutoClosed = false
    /// True when the sidebar was closed to give the PDF Reader the whole window; it comes back when the reader closes.
    @State private var sidebarClosedForReader = false

    #if DEBUG
    @State private var showsWidgetGallery = false
    #endif

    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    @State private var showsLoadProblem = false

    var body: some View {
        @Bindable var router = router
        NavigationSplitView(columnVisibility: $columnVisibility) {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: Layout.sidebarWidth, max: 340)
        } detail: {
            Group {
                if let id = router.liveSessionID, store.note(id) != nil {
                    LiveSessionScreen(noteID: id).id(id)
                } else if let id = router.reviewingSessionID, store.note(id) != nil {
                    SessionReviewScreen(noteID: id).id(id)
                } else if let id = router.openNoteID, let pdf = router.readingPDF {
                    PDFReaderView(noteID: id, attachmentID: pdf).id(pdf)
                } else if let id = router.openNoteID, store.note(id) != nil {
                    NoteEditor(noteID: id).id(id)
                } else if router.showsGarden {
                    GardenView()
                } else if router.isSearching {
                    SearchView()
                } else if router.filter == .untagged {
                    UntaggedView()
                } else {
                    LibraryView(filter: router.filter)
                }
            }
            .frame(minWidth: Layout.minDetailWidth, maxWidth: .infinity, maxHeight: .infinity)
            .background(CNColor.bgCanvas)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #else
            // No "Garden" in the title bar; the window keeps its name for the Window menu.
            .toolbar(removing: .title)
            #endif
        }
        .navigationSplitViewStyle(.balanced)
        #if os(macOS)
        .frame(minWidth: Layout.minWindowWidth, minHeight: 480)
        #endif
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { adaptSidebar(toWidth: $0) }
        .tint(CNColor.accentDefault)
        .toastHost($router.toast) { router.runToastAction() }
        .onChange(of: router.readingPDF != nil || router.liveSessionID != nil || router.reviewingSessionID != nil) { _, full in readerChanged(full) }
        .onChange(of: router.sidebarToggleCount) {
            sidebarAutoClosed = false
            sidebarClosedForReader = false
            withAnimation(CNMotion.emphasized()) {
                columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
            }
        }
        #if os(iOS)
        .sheet(isPresented: $router.showsSettings) { SettingsView() }
        #else
        // Buttons in the app that ask for Settings open the Settings window.
        .onChange(of: router.showsSettings) { _, show in
            guard show else { return }
            router.showsSettings = false
            openSettings()
        }
        #endif
        .alert("Your notes couldn’t be opened", isPresented: $showsLoadProblem) {
            Button("OK") {}
        } message: {
            Text("Your notes file is still on this device and Garden won’t change it. For now, new notes are saved in a separate recovery file.")
        }
        .sheet(item: $router.managingSharing) { ManageSharingView(space: $0.space, noteID: $0.noteID) }
        .noteImporter(isPresented: $router.showsNoteImport, store: store, router: router)
        .sheet(isPresented: $router.showsStartSession) { StartSessionView() }
        #if os(macOS)
        .sheet(isPresented: $router.showsZoteroImport) { ZoteroImportView() }
        #if DEBUG
        // `-CNZoteroImport` opens File › Import from Zotero on launch.
        .task {
            if ProcessInfo.processInfo.arguments.contains("-CNZoteroImport") {
                try? await Task.sleep(for: .seconds(1)); router.showsZoteroImport = true
            }
        }
        #endif
        #endif
        #if DEBUG
        .sheet(isPresented: $showsWidgetGallery) { WidgetGallery() }
        #endif
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-CNWidgetGallery") { showsWidgetGallery = true }

            if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-CNOpenURL"), i + 1 < ProcessInfo.processInfo.arguments.count,
               let url = URL(string: ProcessInfo.processInfo.arguments[i + 1]) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { router.handle(url: url, store: store) }
            }
            #endif
            router.launch(store: store)
            #if DEBUG
            // `-CNImport <path>` imports a file or folder on launch.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-CNImport"), i + 1 < args.count {
                router.importNotes(from: [URL(fileURLWithPath: args[i + 1])], store: store)
                // `-CNImportOpen <title>` then opens one of the imported notes.
                if let j = args.firstIndex(of: "-CNImportOpen"), j + 1 < args.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { router.openLink(title: args[j + 1], from: nil, in: store) }
                }
            }
            #endif
            showsLoadProblem = store.couldNotReadLibrary
            // After the split view has restored its own state, or it undoes this.
            DispatchQueue.main.async { readerChanged(router.readingPDF != nil || router.liveSessionID != nil || router.reviewingSessionID != nil) }
        }
    }

    /// The reader gets the whole window; the sidebar comes back when it closes (unless the person changed it meanwhile).
    private func readerChanged(_ reading: Bool) {
        if reading, columnVisibility != .detailOnly {
            sidebarClosedForReader = true
            withAnimation(CNMotion.emphasized()) { columnVisibility = .detailOnly }
        } else if !reading, sidebarClosedForReader {
            sidebarClosedForReader = false
            withAnimation(CNMotion.emphasized()) { columnVisibility = .all }
        }
    }

    /// Close the sidebar when the window gets too narrow for it and the note side by side,
    /// and bring it back when there's room again. Two thresholds so it doesn't flicker at the edge.
    private func adaptSidebar(toWidth width: CGFloat) {
        if width < Layout.sidebarCloseWidth, columnVisibility != .detailOnly {
            sidebarAutoClosed = true
            withAnimation(CNMotion.emphasized()) { columnVisibility = .detailOnly }
        } else if width >= Layout.sidebarReopenWidth, sidebarAutoClosed {
            sidebarAutoClosed = false
            withAnimation(CNMotion.emphasized()) { columnVisibility = .all }
        }
    }
}

enum Layout {
    #if os(macOS)
    static let sidebarWidth: CGFloat = 240
    static let columnTop: CGFloat = 24
    #else
    static let sidebarWidth: CGFloat = 280
    static let columnTop: CGFloat = 24
    #endif
    /// Reading column (48em measure at 17pt ≈ 760pt in Figma).
    static let columnWidth: CGFloat = 760
    static let gutter: CGFloat = 32
    /// The window can't be made narrower than this (Mac).
    static let minWindowWidth: CGFloat = 600
    /// The note side never gets squeezed below this; below it the sidebar closes instead.
    static let minDetailWidth: CGFloat = 480
    /// Window widths where the sidebar closes / reopens on its own.
    static let sidebarCloseWidth: CGFloat = sidebarWidth + minDetailWidth + 40
    static let sidebarReopenWidth: CGFloat = sidebarCloseWidth + 60
}

/// Content in the 760pt reading column with side gutters.
/// Lists sit at the leading edge, next to the sidebar; the editor stays centered.
struct ReadingColumn<Content: View>: View {
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: Layout.columnWidth, alignment: .leading)
            .padding(.horizontal, Layout.gutter)
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
}

/// "‹ Today" link at the top of a column (Figma nav bar). Its key (Esc) is the Go › Back command.
struct BackLink: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("‹ \(title)").cnTextStyle(.labelButton).foregroundStyle(CNColor.accentDefault)
                .frame(minHeight: CNSpace.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(title)")
    }
}
