//  AttachmentViews.swift
//  L2/L3: a PDF in a note shows as a Preview card (first page, PDF · N PAGES, title) or as a one-line Link.
//  Right after it's added, an inline "Show as  Link | Preview | Open in reader" choice appears under it.
//  Long-press / right-click a card to switch Link ↔ Preview or remove it (with Undo).

import SwiftUI
import UniformTypeIdentifiers
import CaptionNotesUI

/// A file that's in iCloud but not on this device: how it's coming along, or a way to get it.
struct CloudFileStatus: View {
    let files: CloudFiles
    let name: String
    let kind: String

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            switch files.phases[name] {
            case .downloading(let done):
                Text("Getting the \(kind) from iCloud…").cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                ProgressView(value: min(1, max(0, done)))
            case .failed(let message):
                Text("The \(kind) isn’t on this device yet").cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                Text(message).cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
                button("Try Again")
            case nil:
                Text("The \(kind) is in iCloud").cnTextStyle(.labelSmall).foregroundStyle(CNColor.textPrimary)
                button("Download")
            }
        }
        .padding(CNSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg).strokeBorder(CNColor.borderDefault))
    }

    private func button(_ title: String) -> some View {
        Button { Task { await files.download(name) } } label: {
            Label(title, systemImage: "icloud.and.arrow.down").cnTextStyle(.labelSmall).frame(minHeight: CNSpace.minTarget)
        }
        .buttonStyle(.plain).foregroundStyle(CNColor.accentText)
    }
}

struct AttachmentView: View {
    let attachment: Attachment
    let noteID: Note.ID
    /// Show the inline "Show as" choice (only for the PDF that was just added).
    var showsChoice: Bool
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var thumbnail: Image?

    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Button { router.openPDF(attachment.id, in: noteID) } label: { content }
                .buttonStyle(PressScaleStyle())
                .contextMenu { menu }
                .accessibilityLabel("PDF, \(attachment.title), \(attachment.pageCount) pages")
                .accessibilityHint("Opens in the reader")
            if showsChoice { choice.transition(.opacity.combined(with: .move(edge: .top))) }
        }
        .task(id: "\(attachment.fileName) \(thumbnail == nil ? store.cloud?.files.arrivals ?? 0 : 0)") { thumbnail = await ThumbnailCache.shared.image(for: attachment) }
    }

    @ViewBuilder private var content: some View {
        switch attachment.display {
        case .preview:
            LinkPreview(.pdfCard(title: attachment.title, pages: attachment.pageCount, highlights: attachment.highlightCount, linkedTo: nil),
                        thumbnail: thumbnail)
        case .link:
            Label(attachment.title, systemImage: "doc.richtext")
                .cnTextStyle(.callout)
                .foregroundStyle(CNColor.accentText)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: CNRadius.sm).fill(CNColor.accentSubtle))
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Open in Reader", systemImage: "book") { router.openPDF(attachment.id, in: noteID) }
        if attachment.display == .preview {
            Button("Show as Link", systemImage: "link") { store.setDisplay(.link, for: attachment.id, in: noteID) }
        } else {
            Button("Show as Preview", systemImage: "rectangle.text.magnifyingglass") { store.setDisplay(.preview, for: attachment.id, in: noteID) }
        }
        Divider()
        Button("Remove from Note", systemImage: "trash", role: .destructive) { router.removeAttachment(attachment.id, from: noteID, in: store) }
    }

    private var choice: some View {
        HStack(spacing: CNSpace.s2) {
            Text("Show as").cnTextStyle(.footnote).foregroundStyle(CNColor.textSecondary)
            choiceChip("Link", symbol: "link", selected: attachment.display == .link) {
                store.setDisplay(.link, for: attachment.id, in: noteID)
            }
            choiceChip("Preview", symbol: "rectangle.text.magnifyingglass", selected: attachment.display == .preview) {
                store.setDisplay(.preview, for: attachment.id, in: noteID)
            }
            choiceChip("Open in reader", symbol: nil, selected: false) { router.openPDF(attachment.id, in: noteID) }
        }
    }

    private func choiceChip(_ title: String, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .medium)) }
                Text(title).cnTextStyle(.labelSmall)
            }
            .foregroundStyle(selected ? CNColor.accentText : CNColor.textPrimary)
            .padding(.horizontal, 12).frame(minHeight: 36)
            .background(Capsule().fill(selected ? CNColor.accentSubtle : CNColor.bgSubtle))
            .overlay { if selected { Capsule().strokeBorder(CNColor.borderFocus, lineWidth: 1.5) } }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Dashed outline + hint shown while a PDF is dragged over a drop target.
struct DropHighlight: View {
    let message: String
    var body: some View {
        RoundedRectangle(cornerRadius: CNRadius.xl, style: .continuous)
            .strokeBorder(CNColor.borderFocus, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .background(RoundedRectangle(cornerRadius: CNRadius.xl, style: .continuous).fill(CNColor.accentSubtle.opacity(0.55)))
            .overlay {
                Label(message, systemImage: "doc.badge.plus")
                    .cnTextStyle(.labelButton)
                    .foregroundStyle(CNColor.accentText)
                    .padding(.horizontal, CNSpace.s4).padding(.vertical, CNSpace.s3)
                    .background(Capsule().fill(CNColor.bgSurface))
                    .cnElevation(.floating)
            }
            .padding(CNSpace.s3)
            .allowsHitTesting(false)
            .transition(.opacity)
            .accessibilityHidden(true)
    }
}

/// Imports dropped or picked PDFs and reports failures as an error toast.
@MainActor
enum PDFImport {
    static func providers(_ providers: [NSItemProvider], router: Router,
                          onImport: @escaping @MainActor ([Attachment]) -> Void) {
        AttachmentStore.loadPDFs(from: providers) { report($0, router: router, onImport: onImport) }
    }

    static func files(_ urls: [URL], router: Router, onImport: @escaping @MainActor ([Attachment]) -> Void) {
        let results = urls.map { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return Result { try AttachmentStore.importPDF(from: url) }
        }
        report(results, router: router, onImport: onImport)
    }

    private static func report(_ results: [Result<Attachment, Error>], router: Router,
                               onImport: @MainActor ([Attachment]) -> Void) {
        let added = results.compactMap { try? $0.get() }
        let failures = results.compactMap { r -> Error? in if case .failure(let e) = r { e } else { nil } }
        if !added.isEmpty { onImport(added) }
        if let first = failures.first {
            let message = failures.count == 1 ? first.localizedDescription
                : "\(failures.count) items couldn’t be added. Only PDFs can be added for now."
            router.showToast(Toast(.error, message))
        }
    }
}

extension View {
    /// Accept dropped PDFs. `onImport` gets the imported attachments; failures show as an error toast.
    func pdfDropTarget(isTargeted: Binding<Bool>, router: Router,
                       onImport: @escaping @MainActor ([Attachment]) -> Void) -> some View {
        onDrop(of: AttachmentStore.dropTypes, isTargeted: isTargeted) { providers in
            PDFImport.providers(providers, router: router, onImport: onImport)
            return true
        }
    }

    /// Files picker for PDFs (iPad: the easiest way to add one without Split View).
    func pdfImporter(isPresented: Binding<Bool>, router: Router,
                     onImport: @escaping @MainActor ([Attachment]) -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                PDFImport.files(urls, router: router, onImport: onImport)
            case .failure(let error):
                router.showToast(Toast(.error, error.localizedDescription))
            }
        }
    }
}
