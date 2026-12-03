//  NoteImport.swift
//  File › Import Notes…: Markdown and text files, folders of them, and Bear's files (.bear, .bearnote, .textbundle,
//  .textpack, .bear2bk, which are zip files or folders). Bear can save many notes joined in one Markdown file; those
//  become separate notes again, so the [[links]] between them work.

import Compression
import Foundation

struct ImportedNote: Equatable {
    var title: String
    var body: String
}

enum NoteImport {
    /// One Markdown file, with the pictures that came with it (by path, relative to the file).
    struct Source {
        var name: String
        var text: String
        var images: [String: Data] = [:]
    }

    enum Failure: LocalizedError {
        case unreadable(String), tooLarge(String), noNotes
        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "“\(name)” couldn’t be read."
            case .tooLarge(let name): "“\(name)” is too large to import."
            case .noNotes: "No notes found. Choose Markdown, text or Bear files."
            }
        }
    }

    static let textTypes: Set<String> = ["md", "markdown", "mdown", "txt"]
    static let zipTypes: Set<String> = ["bear", "bearnote", "textpack", "bear2bk", "zip"]
    static let imageTypes: Set<String> = ["jpg", "jpeg", "png", "gif", "heic", "webp", "tiff", "tif", "bmp"]

    // MARK: Text → notes (pure)

    static func notes(from sources: [Source], saveImage: (Data) -> String? = { _ in nil }) -> [ImportedNote] {
        var linked = Set<String>()
        for s in sources {
            let ns = s.text as NSString
            for link in NoteMarkup.links(in: s.text) {
                linked.insert(key(NoteMarkup.linkTitle(ns.substring(with: link.inner))))
            }
        }
        return sources.flatMap { source in
            let withImages = placeImages(in: source, save: saveImage)
            return split(PasteMarkdown.normalizeNewlines(withImages), name: source.name, linked: linked)
                .map { ImportedNote(title: $0.title, body: clean($0.body)) }
        }
        .filter { !$0.title.isEmpty || !$0.body.isEmpty }
    }

    static func key(_ title: String) -> String { title.trimmingCharacters(in: .whitespaces).lowercased() }

    /// The first "# " line is the title. Later ones start a new note only if something links to them;
    /// others are headings inside the note.
    private static func split(_ text: String, name: String, linked: Set<String>) -> [ImportedNote] {
        var result: [ImportedNote] = []
        var title: String?
        var body: [String] = []
        var fenced = false
        func flush() {
            let text = body.joined(separator: "\n")
            if title != nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.append(ImportedNote(title: title ?? name, body: text))
            }
            body = []
        }
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle() }
            if !fenced, line.hasPrefix("# ") {
                let heading = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                let first = title == nil && body.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
                if first || linked.contains(key(heading)) {
                    if !first { flush() }
                    title = heading
                    body = []
                    continue
                }
            }
            body.append(line)
        }
        flush()
        return result
    }

    private static let starItalic = try! NSRegularExpression(pattern: #"(?<![*\p{L}\p{N}\\])\*(?![*\s])([^*\n]+?)(?<!\s)\*(?![*\p{L}\p{N}])"#)

    /// Markdown as Bear writes it → as Garden writes it. Code blocks are left alone.
    static func clean(_ body: String) -> String {
        var fenced = false
        let lines = PasteMarkdown.normalizeTables(body).components(separatedBy: "\n").map { raw -> String in
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle(); return raw }
            if fenced { return raw }
            // Bear marks the end of a list with an invisible character.
            var line = raw.replacingOccurrences(of: "\u{2800}", with: "")
            while line.last == " " || line.last == "\t" { line.removeLast() }
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            var rest = String(line.dropFirst(indent.count))
            if rest.hasPrefix("* ") || rest.hasPrefix("+ ") { rest = "- " + rest.dropFirst(2) }
            rest = starItalic.stringByReplacingMatches(in: rest, range: NSRange(location: 0, length: (rest as NSString).length),
                                                       withTemplate: "_$1_")
            return indent + rest
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let imageRegex = try! NSRegularExpression(pattern: #"!\[[^\]\n]*\]\(([^)\n]+)\)(?:<!--.*?-->)?"#)

    /// Pictures that came with the file are saved and put on a line of their own. Others are left as they are.
    private static func placeImages(in source: Source, save: (Data) -> String?) -> String {
        let out = NSMutableString(string: source.text)
        var saved: [String: String] = [:]
        for match in imageRegex.matches(in: source.text, range: NSRange(location: 0, length: out.length)).reversed() {
            let raw = (source.text as NSString).substring(with: match.range(at: 1))
            let path = raw.removingPercentEncoding ?? raw
            guard let data = source.images[path], let name = saved[path] ?? save(data) else { continue }
            saved[path] = name
            let end = NSMaxRange(match.range)
            let before = match.range.location > 0 && out.character(at: match.range.location - 1) != 10 ? "\n" : ""
            let after = end < out.length && out.character(at: end) != 10 ? "\n" : ""
            out.replaceCharacters(in: match.range, with: before + NoteImages.markdown(name) + after)
        }
        return out as String
    }

    // MARK: Files → text

    /// Reads chosen files and folders. Files inside a folder that aren't notes are skipped.
    static func sources(at urls: [URL]) throws -> [Source] {
        var result: [Source] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            result += try read(url)
        }
        return result
    }

    private static func read(_ url: URL) throws -> [Source] {
        let ext = url.pathExtension.lowercased()
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if values?.isDirectory == true {
            var files: [String: Data] = [:]
            let root = url.resolvingSymlinksInPath()
            let prefix = root.path + "/"
            let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                                       options: [.skipsHiddenFiles])
            var total = 0
            while let file = found?.nextObject() as? URL {
                let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                let type = file.pathExtension.lowercased()
                guard info?.isRegularFile == true, textTypes.contains(type) || imageTypes.contains(type)
                        || (zipTypes.contains(type) && type != "zip") else { continue }
                total += info?.fileSize ?? 0
                guard total <= ZipReader.maxTotal else { throw Failure.tooLarge(url.lastPathComponent) }
                let path = file.resolvingSymlinksInPath().path
                guard path.hasPrefix(prefix), let data = try? Data(contentsOf: file) else { continue }
                files[String(path.dropFirst(prefix.count))] = data
            }
            return try sources(in: files, name: url.lastPathComponent)
        }
        guard textTypes.contains(ext) || zipTypes.contains(ext) else { throw Failure.unreadable(url.lastPathComponent) }
        guard (values?.fileSize ?? 0) <= ZipReader.maxTotal else { throw Failure.tooLarge(url.lastPathComponent) }
        guard let data = try? Data(contentsOf: url) else { throw Failure.unreadable(url.lastPathComponent) }
        return try sources(in: [url.lastPathComponent: data], name: url.lastPathComponent)
    }

    /// Files by path → Markdown files with their pictures.
    private static func sources(in files: [String: Data], name: String, depth: Int = 0) throws -> [Source] {
        var result: [Source] = []
        for path in files.keys.sorted() {
            let ns = path as NSString
            let ext = ns.pathExtension.lowercased()
            let folder = ns.deletingLastPathComponent
            if zipTypes.contains(ext) {
                guard depth < 2 else { continue }
                guard let inside = ZipReader.files(in: files[path]!) else { throw Failure.unreadable(ns.lastPathComponent) }
                result += try sources(in: inside, name: ns.lastPathComponent, depth: depth + 1)
                continue
            }
            guard textTypes.contains(ext) else { continue }
            guard let text = string(files[path]!) else { throw Failure.unreadable(ns.lastPathComponent) }
            // "My note.textbundle/text.md" is called "My note".
            let bundle = (folder as NSString).lastPathComponent
            let inBundle = (bundle as NSString).pathExtension.lowercased() == "textbundle"
                || (folder.isEmpty && (name as NSString).pathExtension.lowercased() == "textbundle")
            let title = (((inBundle ? (bundle.isEmpty ? name : bundle) : ns.lastPathComponent)) as NSString).deletingPathExtension
            var images: [String: Data] = [:]
            let prefix = folder.isEmpty ? "" : folder + "/"
            for (other, data) in files where other.hasPrefix(prefix) && imageTypes.contains((other as NSString).pathExtension.lowercased()) {
                images[String(other.dropFirst(prefix.count))] = data
            }
            result.append(Source(name: title, text: text, images: images))
        }
        return result
    }

    private static func string(_ data: Data) -> String? {
        var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        if text?.hasPrefix("\u{FEFF}") == true { text?.removeFirst() }
        return text
    }
}

/// Reads a zip file in memory (Bear's files are zips). Nothing is written to disk.
enum ZipReader {
    static let maxTotal = 500 * 1024 * 1024

    /// Files by path; nil if it isn't a readable zip.
    static func files(in archive: Data) -> [String: Data]? {
        let d = [UInt8](archive)
        func u16(_ i: Int) -> Int? { i >= 0 && i + 2 <= d.count ? Int(d[i]) | Int(d[i + 1]) << 8 : nil }
        func u32(_ i: Int) -> Int? {
            guard let low = u16(i), let high = u16(i + 2) else { return nil }
            return low | high << 16
        }
        // The directory's end record is in the last 64 KB.
        guard d.count >= 22,
              let end = stride(from: d.count - 22, through: max(0, d.count - 22 - 65_535), by: -1).first(where: { u32($0) == 0x0605_4B50 }),
              let count = u16(end + 10), var at = u32(end + 16) else { return nil }
        var result: [String: Data] = [:]
        var total = 0
        for _ in 0..<count {
            guard u32(at) == 0x0201_4B50, let flags = u16(at + 8), let method = u16(at + 10),
                  let packed = u32(at + 20), let size = u32(at + 24), let nameLength = u16(at + 28),
                  let extra = u16(at + 30), let comment = u16(at + 32), let local = u32(at + 42),
                  at + 46 + nameLength <= d.count else { return nil }
            let name = String(decoding: d[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            at += 46 + nameLength + extra + comment
            if name.hasSuffix("/") || name.hasPrefix("__MACOSX/") { continue }
            guard flags & 1 == 0, u32(local) == 0x0403_4B50, let n = u16(local + 26), let e = u16(local + 28) else { return nil }
            let start = local + 30 + n + e
            total += size
            guard start + packed <= d.count, total <= maxTotal else { return nil }
            let bytes = Array(d[start..<(start + packed)])
            switch method {
            case 0: result[name] = Data(bytes)
            case 8:
                var out = [UInt8](repeating: 0, count: max(1, size))
                let written = compression_decode_buffer(&out, size, bytes, bytes.count, nil, COMPRESSION_ZLIB)
                guard written == size else { return nil }
                result[name] = Data(out.prefix(size))
            default: return nil
            }
        }
        return result
    }
}

extension NoteStore {
    struct ImportResult {
        var added: [Note.ID] = []
        /// Title-only notes (made by following a link) that now have their text.
        var filled: [Note.ID] = []
        var skipped = 0
    }

    /// Adds imported notes. A note that's already here word for word is skipped; an empty one with the same title is filled.
    func importNotes(_ imported: [ImportedNote]) -> ImportResult {
        var result = ImportResult()
        for item in imported {
            let same = liveNotes.filter { NoteImport.key($0.title) == NoteImport.key(item.title) }
            if same.contains(where: { $0.body == item.body }) { result.skipped += 1; continue }
            if let empty = same.first(where: {
                $0.kind == .note && $0.attachments.isEmpty && $0.transcript.isEmpty && $0.synthesisOf == nil
                    && $0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) {
                update(empty.id) { $0.body = item.body }
                result.filled.append(empty.id)
            } else {
                let id = create()
                update(id) { $0.title = item.title; $0.body = item.body }
                result.added.append(id)
            }
        }
        return result
    }
}
