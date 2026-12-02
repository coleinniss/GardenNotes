//  TextEditing.swift
//  Pure text transforms behind the format toolbar. They work on UTF-16 offsets so they're
//  independent of String.Index validity and easy to test.

import Foundation

struct TextEdit: Equatable {
    var text: String
    /// Selected range after the edit, in UTF-16 offsets.
    var selection: Range<Int>
}

enum TextEditing {
    /// Wrap the selection in a marker (`**` for bold). With no selection, insert the pair and put the cursor inside.
    static func wrap(_ text: String, selection: Range<Int>, marker: String) -> TextEdit {
        let ns = text as NSString
        let selected = ns.substring(with: NSRange(selection))
        let m = marker.utf16.count
        // Toggle off when the selection is already wrapped.
        if selected.hasPrefix(marker), selected.hasSuffix(marker), selected.utf16.count >= 2 * m {
            let inner = String(selected.dropFirst(marker.count).dropLast(marker.count))
            let out = ns.replacingCharacters(in: NSRange(selection), with: inner)
            return TextEdit(text: out, selection: selection.lowerBound..<(selection.lowerBound + inner.utf16.count))
        }
        let out = ns.replacingCharacters(in: NSRange(selection), with: marker + selected + marker)
        let start = selection.lowerBound + m
        return TextEdit(text: out, selection: start..<(start + selected.utf16.count))
    }

    /// Insert text at the cursor (replacing any selection).
    static func insert(_ insertion: String, in text: String, selection: Range<Int>) -> TextEdit {
        let out = (text as NSString).replacingCharacters(in: NSRange(selection), with: insertion)
        let end = selection.lowerBound + insertion.utf16.count
        return TextEdit(text: out, selection: end..<end)
    }

    /// Range of the line that contains `offset`, without its newline.
    static func lineRange(in text: String, at offset: Int) -> Range<Int> {
        let r = (text as NSString).lineRange(for: NSRange(location: min(offset, text.utf16.count), length: 0))
        var end = r.location + r.length
        if end > r.location, (text as NSString).character(at: end - 1) == 10 { end -= 1 }
        return r.location..<end
    }

    static let headingPrefixes = ["# ", "## ", "### ", "#### "]
    static let listPrefixes = ["- [ ] ", "- [x] ", "- ", "> "]

    /// "3. " at the start of a line, if any.
    static func numberedPrefix(of line: String) -> String? {
        line.range(of: #"^\d{1,4}\. "#, options: .regularExpression).map { String(line[$0]) }
    }

    /// Numbered list: continues the number on the line above ("2. " after "1. …"), or starts at 1.
    static func numberedPrefix(in text: String, selection: Range<Int>) -> String {
        let line = lineRange(in: text, at: selection.lowerBound)
        guard line.lowerBound > 0 else { return "1. " }
        let above = (text as NSString).substring(with: NSRange(lineRange(in: text, at: line.lowerBound - 1)))
        guard let p = numberedPrefix(of: above), let n = Int(p.dropLast(2)) else { return "1. " }
        return "\(n + 1). "
    }

    /// Heading level (1…4) of the line at `offset`, if any.
    static func headingLevel(in text: String, at offset: Int) -> Int? {
        let line = (text as NSString).substring(with: NSRange(lineRange(in: text, at: offset)))
        return headingPrefixes.lastIndex { line.hasPrefix($0) }.map { $0 + 1 }
    }

    /// Set the line's block prefix (heading or list). Applying the same prefix again removes it.
    static func setLinePrefix(_ prefix: String?, in text: String, selection: Range<Int>) -> TextEdit {
        let line = lineRange(in: text, at: selection.lowerBound)
        let ns = text as NSString
        let content = ns.substring(with: NSRange(line))
        let existing = (headingPrefixes.reversed() + listPrefixes).first { content.hasPrefix($0) } ?? numberedPrefix(of: content)
        var stripped = content
        if let existing { stripped.removeFirst(existing.count) }
        let sameNumbered = existing.flatMap(numberedPrefix(of:)) != nil && prefix.flatMap(numberedPrefix(of:)) != nil
        let newPrefix = (existing == prefix || sameNumbered) ? "" : (prefix ?? "")
        let out = ns.replacingCharacters(in: NSRange(line), with: newPrefix + stripped)
        let shift = newPrefix.utf16.count - (existing?.utf16.count ?? 0)
        let lower = max(line.lowerBound, selection.lowerBound + shift)
        let upper = max(lower, selection.upperBound + shift)
        return TextEdit(text: out, selection: lower..<upper)
    }

    /// Flip `- [ ]` ↔ `- [x]` on the line at `offset`. Returns nil when the line isn't a checklist item.
    static func toggleCheckbox(in text: String, at offset: Int) -> String? {
        let line = lineRange(in: text, at: offset)
        let ns = text as NSString
        let content = ns.substring(with: NSRange(line))
        if content.hasPrefix("- [ ] ") {
            return ns.replacingCharacters(in: NSRange(location: line.lowerBound, length: 6), with: "- [x] ")
        }
        if content.hasPrefix("- [x] ") {
            return ns.replacingCharacters(in: NSRange(location: line.lowerBound, length: 6), with: "- [ ] ")
        }
        return nil
    }
}

private extension NSRange {
    init(_ r: Range<Int>) { self.init(location: r.lowerBound, length: r.count) }
}
