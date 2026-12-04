//  AttachmentStore.swift
//  Imports PDFs (drag and drop, Files picker) and renders first-page thumbnails with PDFKit.

import CryptoKit
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum AttachmentError: LocalizedError {
    case notPDF(String), unreadable(String), copyFailed(String)
    var errorDescription: String? {
        switch self {
        case .notPDF(let name): "“\(name)” isn’t a PDF. Only PDFs can be added for now."
        case .unreadable(let name): "“\(name)” couldn’t be opened. It may be damaged or password-protected."
        case .copyFailed(let name): "“\(name)” couldn’t be saved. Check that there’s enough space and try again."
        }
    }
}

enum AttachmentStore {
    static var directory: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        #if DEBUG
        if let testDirectory {
            try? FileManager.default.createDirectory(at: testDirectory, withIntermediateDirectories: true)
            return testDirectory
        }
        if DemoMode.isOn, let demo = DemoMode.filesDirectory {
            try? FileManager.default.createDirectory(at: demo, withIntermediateDirectories: true)
            return demo
        }
        #endif
        let dir = base.appendingPathComponent("Attachments", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    #if DEBUG
    /// `-CNSyncTest`: made-up files stay out of the real Attachments folder.
    static let testDirectory: URL? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-CNSyncTest"), i + 1 < args.count else { return nil }
        let url = args[i + 1].contains("/") ? URL(fileURLWithPath: args[i + 1]) : NoteStore.url(named: args[i + 1])
        return url?.deletingPathExtension().appendingPathExtension("files")
    }()
    #endif

    /// Copy a PDF into the attachments folder. Call while the source URL is readable
    /// (inside a drop callback or a security-scoped access).
    static func importPDF(from source: URL, suggestedName: String? = nil) throws -> Attachment {
        let displayName = suggestedName ?? source.lastPathComponent
        let type = UTType(filenameExtension: source.pathExtension)
        guard type?.conforms(to: .pdf) == true else { throw AttachmentError.notPDF(displayName) }
        guard let document = PDFDocument(url: source), !document.isLocked else { throw AttachmentError.unreadable(displayName) }

        let id = UUID()
        let fileName: String
        if let same = copyAlreadyHere(of: source) {
            fileName = same // the same PDF in another note: both use one file (files never change once saved)
        } else {
            fileName = "\(id.uuidString).pdf"
            guard let destination = directory?.appendingPathComponent(fileName) else { throw AttachmentError.copyFailed(displayName) }
            do {
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                throw AttachmentError.copyFailed(displayName)
            }
        }

        StorageCare.markUsed(fileName)

        let metadataTitle = (document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fileTitle = (displayName as NSString).deletingPathExtension
        let title = (metadataTitle?.isEmpty == false && metadataTitle!.count < 120) ? metadataTitle! : fileTitle
        return Attachment(id: id, title: title, fileName: fileName, pageCount: document.pageCount)
    }

    /// A PDF already in the attachments folder with exactly the same bytes, so it isn't stored twice.
    /// Only files of the same size are read and compared.
    static func copyAlreadyHere(of source: URL) -> String? {
        guard let directory, let size = fileSize(source),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return nil }
        var sourceHash: SHA256.Digest?
        for name in names.sorted() where name.hasSuffix(".pdf") && CloudFiles.isSafe(name) {
            let candidate = directory.appendingPathComponent(name)
            guard fileSize(candidate) == size else { continue }
            if sourceHash == nil { sourceHash = hash(of: source) }
            guard let sourceHash else { return nil }
            if hash(of: candidate) == sourceHash { return name }
        }
        return nil
    }

    static func fileSize(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
    }

    /// Read in 1 MB pieces, so a big textbook isn't loaded whole.
    static func hash(of url: URL) -> SHA256.Digest? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            // nil or empty at the end of the file.
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        } catch {
            return nil
        }
        return hasher.finalize()
    }

    /// Load PDFs from drop item providers. Each file is copied inside the provider callback,
    /// before the system removes its temporary copy. Completion runs on the main actor.
    static func loadPDFs(from providers: [NSItemProvider],
                         completion: @escaping @MainActor ([Result<Attachment, Error>]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var results: [Result<Attachment, Error>] = []
        func append(_ r: Result<Attachment, Error>) { lock.lock(); results.append(r); lock.unlock() }

        for provider in providers {
            group.enter()
            if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                let name = provider.suggestedName.map { $0.hasSuffix(".pdf") ? $0 : $0 + ".pdf" }
                _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.pdf.identifier) { url, error in
                    if let url {
                        append(Result { try importPDF(from: url, suggestedName: name) })
                    } else {
                        append(.failure(error ?? AttachmentError.unreadable(name ?? "The file")))
                    }
                    group.leave()
                }
            } else if provider.canLoadObject(ofClass: URL.self) {
                // Finder and some apps only offer a file URL.
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.isFileURL {
                        let scoped = url.startAccessingSecurityScopedResource()
                        append(Result { try importPDF(from: url) })
                        if scoped { url.stopAccessingSecurityScopedResource() }
                    } else {
                        append(.failure(AttachmentError.notPDF(url?.lastPathComponent ?? "That item")))
                    }
                    group.leave()
                }
            } else {
                append(.failure(AttachmentError.notPDF(provider.suggestedName ?? "That item")))
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(results) }
        }
    }

    /// Types a drop target should accept.
    static let dropTypes: [UTType] = [.pdf, .fileURL]
}

// MARK: - Thumbnails

/// First page of a PDF, rendered once and cached for the session.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private var images: [String: Image] = [:]

    func image(for attachment: Attachment, size: CGSize = CGSize(width: 112, height: 144)) async -> Image? {
        if let cached = images[attachment.fileName] { return cached }
        guard let url = attachment.fileURL else { return nil }
        let rendered: Image? = await Task.detached(priority: .utility) {
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return nil }
            let thumb = page.thumbnail(of: size, for: .cropBox)
            #if os(macOS)
            return Image(nsImage: thumb)
            #else
            return Image(uiImage: thumb)
            #endif
        }.value
        if let rendered { images[attachment.fileName] = rendered } // not here yet: tried again
        return rendered
    }
}
