//  NoteImages.swift
//  L4/L5 images in a note. An image is a line of its own in the note's Markdown, "![](image-<id>.jpg)",
//  with the file kept next to the PDFs (Attachments folder). The editor draws it in place of the line.
//  Big photos are scaled down (longest side 2400 px) when they're added; files over 25 MB are refused.

import Foundation
import ImageIO
import UniformTypeIdentifiers
@preconcurrency import Vision
#if os(macOS)
import AppKit
typealias NoteImage = NSImage
#else
import UIKit
typealias NoteImage = UIImage
#endif

enum NoteImageError: LocalizedError, Equatable {
    case tooLarge, unreadable

    var errorDescription: String? {
        switch self {
        case .tooLarge: "Couldn’t add this image (over 25 MB)."
        case .unreadable: "Couldn’t add this image (not a picture Garden can read)."
        }
    }
}

enum NoteImages {
    static let maxBytes = 25 * 1024 * 1024
    static let maxPixels = 2400

    /// "![](image-….jpg)" alone on a line.
    private static let lineRegex = try! NSRegularExpression(pattern: #"^!\[([^\]\n]*)\]\(([^)\s]+)\)[ \t]*$"#, options: .anchorsMatchLines)

    struct Found: Equatable {
        /// The whole line, without its newline.
        var line: NSRange
        var fileName: String
    }

    static func images(in text: String) -> [Found] {
        lineRegex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map {
            Found(line: $0.range, fileName: (text as NSString).substring(with: $0.range(at: 2)))
        }
    }

    static func markdown(_ fileName: String) -> String { "![](\(fileName))" }

    static func url(_ fileName: String) -> URL? {
        // Only our own file names: never a path that leaves the Attachments folder.
        guard !fileName.contains("/"), !fileName.hasPrefix(".") else { return nil }
        return AttachmentStore.directory?.appendingPathComponent(fileName)
    }

    // MARK: Adding

    /// Checks, scales down and saves an image; returns its file name.
    static func save(_ data: Data) throws -> String {
        guard data.count <= maxBytes else { throw NoteImageError.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw NoteImageError.unreadable
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // camera photos come out the right way up
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw NoteImageError.unreadable }
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let type = hasAlpha ? UTType.png : UTType.jpeg
        let name = "image-\(UUID().uuidString).\(hasAlpha ? "png" : "jpg")"
        guard let url = url(name) else { throw NoteImageError.unreadable }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { throw NoteImageError.unreadable }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw NoteImageError.unreadable }
        return name
    }

    /// Puts the image on a line of its own at the caret, with the caret on the line after it.
    static func insert(_ fileName: String, in text: String, selection: Range<Int>) -> TextEdit {
        let ns = text as NSString
        let at = selection.lowerBound
        let before = at > 0 && ns.character(at: at - 1) != 10 ? "\n" : ""
        let after = selection.upperBound < ns.length && ns.character(at: selection.upperBound) == 10 ? "" : "\n"
        let insertion = before + markdown(fileName) + after
        let out = ns.replacingCharacters(in: NSRange(selection), with: insertion)
        let end = at + (insertion as NSString).length + (after.isEmpty ? 1 : 0)
        let caret = min(end, (out as NSString).length)
        return TextEdit(text: out, selection: caret..<caret)
    }

    /// Takes the image's line (and its newline) out of the text.
    static func remove(_ fileName: String, from text: String) -> String? {
        guard let found = images(in: text).first(where: { $0.fileName == fileName }) else { return nil }
        let ns = text as NSString
        var r = found.line
        if NSMaxRange(r) < ns.length { r.length += 1 } else if r.location > 0 { r.location -= 1; r.length += 1 }
        return ns.replacingCharacters(in: r, with: "")
    }

    /// Text lines go right under the image (OCR).
    static func insertBelow(_ fileName: String, lines: [String], in text: String) -> String? {
        guard let found = images(in: text).first(where: { $0.fileName == fileName }) else { return nil }
        let ns = text as NSString
        let block = lines.joined(separator: "\n")
        return ns.replacingCharacters(in: NSRange(location: NSMaxRange(found.line), length: 0), with: "\n" + block)
    }

    // MARK: Showing

    nonisolated(unsafe) private static let cache = NSCache<NSString, NoteImage>()

    static func image(_ fileName: String) -> NoteImage? {
        if let hit = cache.object(forKey: fileName as NSString) { return hit }
        guard let url = url(fileName), let image = NoteImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: fileName as NSString)
        return image
    }

    static func cgImage(_ fileName: String) -> CGImage? {
        #if os(macOS)
        return image(fileName)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        return image(fileName)?.cgImage
        #endif
    }

    /// Display size inside a column `width` wide: never wider than the column, never taller than 480 pt.
    static func displaySize(_ fileName: String, width: CGFloat) -> CGSize {
        let column = max(200, width)
        guard let cg = cgImage(fileName) else { return CGSize(width: column, height: 200) } // missing: a placeholder
        let natural = CGSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2) // pixels → points at 2×
        var w = min(column, max(natural.width, min(column, 320)))
        var h = w * CGFloat(cg.height) / CGFloat(max(1, cg.width))
        if h > 480 { w *= 480 / h; h = 480 }
        return CGSize(width: w.rounded(), height: h.rounded())
    }

    // MARK: Text in the image (OCR)

    static func recognizeText(_ fileName: String) async -> [String] {
        guard let url = url(fileName) else { return [] }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            DispatchQueue.global(qos: .userInitiated).async {
                do { try VNImageRequestHandler(url: url).perform([request]) } catch { continuation.resume(returning: []) }
            }
        }
    }
}
