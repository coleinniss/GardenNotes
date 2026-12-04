//  LivePDFPane.swift
//  A PDF beside the live captions (Figma page 15: "captions or PDF left, notes right"), so the session can remember
//  which page was open when each thing was said (PageLinks). Reading only; annotate in the full reader afterwards.

import SwiftUI
import PDFKit
import CaptionNotesUI

/// A PDF chosen to read during a live session.
struct LivePDF: Equatable {
    var noteID: UUID
    var attachmentID: UUID
    var title: String
    var url: URL
}

extension NoteStore {
    /// Every PDF in the library, most recently added first.
    var allPDFs: [LivePDF] {
        liveNotes
            .flatMap { note in note.attachments.map { (note, $0) } }
            .sorted { $0.1.added > $1.1.added }
            .compactMap { note, a in a.fileURL.map { LivePDF(noteID: note.id, attachmentID: a.id, title: a.title, url: $0) } }
    }
}

struct LivePDFPane: View {
    let pdf: LivePDF
    /// Bump with a page to jump there.
    let goTo: (page: Int, token: Int)?
    let onPage: (Int) -> Void
    @Environment(NoteStore.self) private var store
    @State private var page = 0
    @State private var count = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: CNSpace.s2) {
                Image(systemName: "doc.richtext").foregroundStyle(CNColor.accentText)
                Text(pdf.title).cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary).lineLimit(1)
                Spacer()
                if count > 0 {
                    Text("p. \(page + 1) of \(count)").cnTextStyle(.meta).foregroundStyle(CNColor.textTertiary).monospacedDigit()
                }
            }
            .padding(.horizontal, CNSpace.s4)
            .frame(minHeight: 40)
            Rectangle().fill(CNColor.borderDefault).frame(height: 1)
            if let cloud = store.cloud, cloud.isOn, !CloudFiles.isHere(pdf.url.lastPathComponent) {
                CloudFileStatus(files: cloud.files, name: pdf.url.lastPathComponent, kind: "PDF").padding(CNSpace.s4)
                    .id(cloud.files.arrivals)
                    .task(id: pdf.url) { await cloud.files.download(pdf.url.lastPathComponent) }
                Spacer()
            } else {
                PDFKitPage(url: pdf.url, goTo: goTo) { index, total in
                    page = index
                    count = total
                    onPage(index)
                }
                .onAppear { StorageCare.markUsed(pdf.url.lastPathComponent) }
            }
        }
        .background(CNColor.bgSunken)
    }
}

private struct PDFKitPage {
    let url: URL
    let goTo: (page: Int, token: Int)?
    let onPage: (Int, Int) -> Void

    final class Coordinator: NSObject {
        var onPage: (Int, Int) -> Void
        var lastToken = -1
        var url: URL?
        init(onPage: @escaping (Int, Int) -> Void) { self.onPage = onPage }

        private var lastPage = -1

        /// The page taking up most of the pane (PDFKit's current page is whichever crosses the middle).
        @objc func pageChanged(_ note: Notification) {
            guard let view = note.object as? PDFView else { return }
            measure(view)
        }

        func measure(_ view: PDFView) {
            guard let doc = view.document, view.bounds.height > 0 else { return }
            // When two pages fit about equally (a tall pane shows two whole pages), the upper one is being read.
            let areas = view.visiblePages.map { (page: $0, area: visibleArea($0, in: view)) }
            let most = areas.map(\.area).max() ?? 0
            let best = areas.filter { $0.area >= most * 0.9 }.min { doc.index(for: $0.page) < doc.index(for: $1.page) }?.page ?? view.currentPage
            guard let best else { return }
            let index = doc.index(for: best)
            guard index != lastPage else { return }
            lastPage = index
            onPage(index, doc.pageCount)
        }

        private func visibleArea(_ page: PDFPage, in view: PDFView) -> CGFloat {
            let r = view.convert(page.bounds(for: view.displayBox), from: page).intersection(view.bounds)
            return r.isNull ? 0 : r.width * r.height
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPage: onPage) }

    private func make(_ c: Coordinator) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewVisiblePagesChanged, .PDFViewScaleChanged] {
            NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.pageChanged(_:)), name: name, object: view)
        }
        return view
    }

    private func update(_ view: PDFView, _ c: Coordinator) {
        c.onPage = onPage
        if c.url != url {
            c.url = url
            view.document = PDFDocument(url: url)
            // Measure once the view has laid the pages out (earlier, the visible pages aren't known yet).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak view] in view.map { c.measure($0) } }
        }
        if let goTo, goTo.token != c.lastToken, let page = view.document?.page(at: goTo.page) {
            c.lastToken = goTo.token
            DispatchQueue.main.async { view.go(to: page) }
        }
    }
}

#if os(macOS)
extension PDFKitPage: NSViewRepresentable {
    func makeNSView(context: Context) -> PDFView { make(context.coordinator) }
    func updateNSView(_ view: PDFView, context: Context) { update(view, context.coordinator) }
}
#else
extension PDFKitPage: UIViewRepresentable {
    func makeUIView(context: Context) -> PDFView { make(context.coordinator) }
    func updateUIView(_ view: PDFView, context: Context) { update(view, context.coordinator) }
}
#endif
