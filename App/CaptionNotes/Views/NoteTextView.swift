//  NoteTextView.swift
//  The note body editor. It replaces TextEditor so the text can show live formatting:
//  - #tags stay where you type them. While you're typing one it's plain accent-colored text; when you're
//    done (Tab, Return, space, or moving away) it pops into a colored bubble.
//  - "- [ ]" lines show a real checkbox. Click or tap it to check the item off.
//  - Headings and **bold** are styled. Return continues a checklist or bullet list.
//  - A PDF dropped on the text is added to the note (instead of the text view pasting the file's path).
//  The text itself stays plain Markdown-ish text; only how it's drawn changes.

import SwiftUI
import UniformTypeIdentifiers
import CaptionNotesUI
#if os(macOS)
import AppKit
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
#endif

extension NSAttributedString.Key {
    /// Fill color of a finished tag's bubble.
    static let cnTagBubble = NSAttributedString.Key("CNTagBubble")
    /// A checklist marker ("- [ ]"); the value is whether it's checked.
    static let cnCheckbox = NSAttributedString.Key("CNCheckbox")
    /// A line of a quoted annotation ("> …"); the value is the card's bar color. Consecutive lines make one card.
    static let cnQuoteCard = NSAttributedString.Key("CNQuoteCard")
    /// A finished "[[Title]]" link; the value is the title. Click or tap opens that note.
    static let cnNoteLink = NSAttributedString.Key("CNNoteLink")
    /// An image line ("![](image-….jpg)"); the value is an `ImageDrawing`.
    static let cnImage = NSAttributedString.Key("CNImage")
    /// A table row drawn as a grid; the value is a `TableRowDrawing`.
    static let cnTableRow = NSAttributedString.Key("CNTableRow")
    /// A coded quote's card: the value is its code's color, for the card's outline (and its bar).
    static let cnQuoteTint = NSAttributedString.Key("CNQuoteTint")
    /// A coded live quote's words; the value is a `Synthesis.citationLink` back to its caption. Clicking them
    /// (once in a live session, twice elsewhere) calls `onLiveQuote`; they can't be edited.
    static let cnLiveQuote = NSAttributedString.Key("CNLiveQuote")
    /// A coded quote's time ("14:00"), hidden in its line and drawn at the card's bottom right instead.
    static let cnQuoteTime = NSAttributedString.Key("CNQuoteTime")
    /// A code's #tag in a coded quote's source line: its chip is drawn a little bigger than a plain tag's.
    static let cnCodeChip = NSAttributedString.Key("CNCodeChip")
}

/// One table row as the layout manager draws it: each cell's text and where its column is.
final class TableRowDrawing: NSObject {
    let cells: [NSAttributedString]
    /// Left edge (from the text's left edge) and width of each column.
    let columns: [(x: CGFloat, width: CGFloat)]
    let height: CGFloat
    let isHeader: Bool
    static let padX: CGFloat = 10
    static let padY: CGFloat = 7

    init(cells: [NSAttributedString], columns: [(x: CGFloat, width: CGFloat)], height: CGFloat, isHeader: Bool) {
        self.cells = cells; self.columns = columns; self.height = height; self.isHeader = isHeader
    }
}

struct NoteTextStyle: Equatable {
    var fontSize: CGFloat
    var lineHeight: CGFloat
    /// Only used to notice when a tag's color changes.
    var tagColors: [String: TagColor]
    /// Space after a paragraph and its first-line indent, in em (B5 Typography).
    var paragraphSpacing: CGFloat = 0
    var paragraphIndent: CGFloat = 0
    var textFont: FontChoice = .rounded
    var headingFont: FontChoice = .rounded
    var codeFont: FontChoice = .mono

    /// The saved typography; `fontSize` overrides its size (smaller panes).
    init(typography t: Typography, tagColors: [String: TagColor], fontSize: CGFloat? = nil) {
        self.fontSize = fontSize ?? t.fontSize
        self.lineHeight = t.lineHeight
        self.tagColors = tagColors
        self.paragraphSpacing = t.paragraphSpacing
        self.paragraphIndent = t.paragraphIndent
        self.textFont = t.textFont
        self.headingFont = t.headingFont
        self.codeFont = t.codeFont
    }

    init(fontSize: CGFloat, lineHeight: CGFloat, tagColors: [String: TagColor]) {
        self.fontSize = fontSize; self.lineHeight = lineHeight; self.tagColors = tagColors
    }
}

enum NoteFonts {
    static func italic(_ font: PlatformFont) -> PlatformFont {
        #if os(macOS)
        let d = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
        return PlatformFont(descriptor: d, size: font.pointSize) ?? font
        #else
        guard let d = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) else { return font }
        return PlatformFont(descriptor: d, size: font.pointSize)
        #endif
    }

    static func rounded(_ size: CGFloat, _ weight: PlatformFont.Weight = .regular) -> PlatformFont {
        font(size, weight, .rounded)
    }

    static func font(_ size: CGFloat, _ weight: PlatformFont.Weight = .regular, _ choice: FontChoice) -> PlatformFont {
        let base = PlatformFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(choice.systemDesign) else { return base }
        #if os(macOS)
        return PlatformFont(descriptor: descriptor, size: size) ?? base
        #else
        return PlatformFont(descriptor: descriptor, size: size)
        #endif
    }
}

// MARK: - Styling

struct NoteStyler {
    let style: NoteTextStyle
    let tagColor: (String) -> TagColor?
    /// The highlight color of a quoted annotation, from its text; nil draws a neutral bar.
    var quoteColor: (String) -> HighlightColor? = { _ in nil }
    /// Width of the text column; tables are fitted into it. 0 = unknown (tables stay as aligned text).
    var availableWidth: CGFloat = 0

    /// Annotation cards: space inside the card around the text, and outside it between cards and paragraphs.
    static let cardInset: CGFloat = 12
    static let cardTextIndent: CGFloat = 26
    static let cardMargin: CGFloat = 6
    /// Space above and below an image.
    static let imageGap: CGFloat = 8

    /// Extra space on each side of a tag so its bubble doesn't touch the neighboring text.
    static let bubblePad: CGFloat = 5
    /// Tag chips, on a 4 pt grid: padding inside the chip on each side, and the gap outside it.
    static let chipInner: CGFloat = 8
    static let chipGap: CGFloat = 4
    /// Text kerning that makes room for a chip on one side: its inner padding plus the gap.
    static func chipRoom(code: Bool) -> CGFloat { chipInner + (code ? codeChipGrow.width / 2 : 0) + chipGap }
    /// How much bigger a code's #tag chip is than a plain tag's: wider (split across both sides) and taller.
    static let codeChipGrow = CGSize(width: 8, height: 2)
    /// How much taller a plain #tag chip in the notes is than its text.
    static let tagChipGrow: CGFloat = 4
    private static let boldRegex = try! NSRegularExpression(pattern: #"\*\*(?=\S)(.+?)(?<=\S)\*\*"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])_(?=\S)(.+?)(?<=\S)_(?![\p{L}\p{N}_])"#)

    /// Formatting marks that are hidden (zero width): "# " before a heading, "**" and "_" around bold/italic.
    struct Markers {
        /// Heading prefixes ("## "), one per heading line.
        var headingPrefixes: [NSRange] = []
        /// Every hidden mark, plus checkbox markers. The caret never rests inside one.
        var hidden: [NSRange] = []
    }

    private var tracking: CGFloat { style.textFont == .mono ? 0 : style.fontSize * 0.01 }

    /// Body text in the chosen text font.
    func bodyFont(_ size: CGFloat, _ weight: PlatformFont.Weight = .regular) -> PlatformFont {
        NoteFonts.font(size, weight, style.textFont)
    }

    private static let strikeRegex = try! NSRegularExpression(pattern: #"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let markRegex = try! NSRegularExpression(pattern: #"==(?=\S)(.+?)(?<=\S)=="#)
    private static let underlineRegex = try! NSRegularExpression(pattern: #"\+\+(?=\S)(.+?)(?<=\S)\+\+"#)
    /// [text](https://…): the text reads as a link, the address is shown small and quiet.
    private static let webLinkRegex = try! NSRegularExpression(pattern: #"(?<!\[)\[([^\[\]\n]+)\]\(([^()\s]*)\)"#)
    private static let codeRegex = try! NSRegularExpression(pattern: #"(?<!`)`([^`\n]+)`(?!`)"#)

    /// A plain paragraph (not a heading, list item, checkbox, quote or table row): gets paragraph spacing and indent.
    private static func isPlainParagraph(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !TagParser.strip(t).trimmingCharacters(in: .whitespaces).isEmpty else { return false } // tags only
        if t.hasPrefix("#") && TextEditing.headingPrefixes.contains(where: { t.hasPrefix($0) }) { return false }
        for p in ["- ", "* ", "> ", "|", "```"] where t.hasPrefix(p) { return false }
        if t.range(of: #"^\d+[.)] "#, options: .regularExpression) != nil { return false }
        return true
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = max(0, style.fontSize * style.lineHeight - style.fontSize * 1.19)
        return [.font: bodyFont(style.fontSize), .foregroundColor: PlatformColor(CNColor.textPrimary),
                .paragraphStyle: paragraph, .kern: tracking]
    }

    @discardableResult
    func apply(to storage: NSTextStorage, activeTag: NSRange?, activeLink: NSRange? = nil, caret: Int? = nil) -> Markers {
        let text = storage.string
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(baseAttributes, range: full)
        var markers = Markers()
        guard full.length > 0 else { return markers }
        if style.paragraphSpacing > 0 || style.paragraphIndent > 0 {
            let spacing = style.fontSize * style.paragraphSpacing, indent = style.fontSize * style.paragraphIndent
            ns.enumerateSubstrings(in: full, options: [.byParagraphs]) { para, range, enclosing, _ in
                guard let para, Self.isPlainParagraph(para) else { return }
                let paragraph = (baseAttributes[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                paragraph.paragraphSpacing = spacing
                paragraph.firstLineHeadIndent = indent
                storage.addAttribute(.paragraphStyle, value: paragraph, range: enclosing)
            }
        }
        let muted = PlatformColor(CNColor.textTertiary)
        func font(at i: Int) -> PlatformFont {
            storage.attribute(.font, at: i, effectiveRange: nil) as? PlatformFont ?? bodyFont(style.fontSize)
        }
        /// Make a formatting mark invisible and take no space (negative kern = its own width), keeping its font
        /// so the caret stays the right height.
        func hide(_ range: NSRange) {
            for i in range.location..<NSMaxRange(range) {
                let f = font(at: i)
                let width = (ns.substring(with: NSRange(location: i, length: 1)) as NSString).size(withAttributes: [.font: f]).width
                storage.addAttributes([.foregroundColor: PlatformColor.clear, .kern: -width], range: NSRange(location: i, length: 1))
            }
            markers.hidden.append(range)
        }

        // Headings: bigger and bold; the "# " is hidden, so H1 reads as a heading, not a hashtag.
        let scales: [CGFloat] = [1.45, 1.25, 1.12, 1.0]
        ns.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            let content = ns.substring(with: line)
            guard let i = TextEditing.headingPrefixes.lastIndex(where: { content.hasPrefix($0) }) else { return }
            storage.addAttribute(.font, value: NoteFonts.font(style.fontSize * scales[i], .semibold, style.headingFont), range: line)
            let prefix = NSRange(location: line.location, length: i + 2)
            markers.headingPrefixes.append(prefix)
            hide(prefix)
        }

        // Tables ("| a | b |"): a little smaller, header row bold. Columns are lined up at the end, once every
        // other style (bold, tags) has set the widths.
        let tables = NoteTable.blocks(in: text)
        let tableFont = bodyFont((style.fontSize * 0.92).rounded())
        for table in tables {
            for (i, line) in table.lines.enumerated() {
                let header = table.separator == 1 && i == 0
                storage.addAttributes([.font: header ? bodyFont(tableFont.pointSize, .semibold) : tableFont, .kern: 0],
                                      range: line)
            }
        }

        // **bold** and _italic_, with their marks hidden.
        for match in Self.boldRegex.matches(in: text, range: full) {
            let inner = match.range(at: 1)
            storage.addAttribute(.font, value: bodyFont(font(at: inner.location).pointSize, .bold), range: inner)
            hide(NSRange(location: match.range.location, length: 2))
            hide(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }
        for match in Self.italicRegex.matches(in: text, range: full) {
            let inner = match.range(at: 1)
            storage.addAttribute(.font, value: NoteFonts.italic(font(at: inner.location)), range: inner)
            hide(NSRange(location: match.range.location, length: 1))
            hide(NSRange(location: NSMaxRange(match.range) - 1, length: 1))
        }

        // ~~strike~~, ==highlight==, ++underline++, with their marks hidden.
        for match in Self.strikeRegex.matches(in: text, range: full) {
            storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                   .foregroundColor: PlatformColor(CNColor.textSecondary)], range: match.range(at: 1))
            hide(NSRange(location: match.range.location, length: 2))
            hide(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }
        for match in Self.markRegex.matches(in: text, range: full) {
            storage.addAttribute(.backgroundColor, value: PlatformColor(HighlightColor.yellow.fill), range: match.range(at: 1))
            hide(NSRange(location: match.range.location, length: 2))
            hide(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }
        for match in Self.underlineRegex.matches(in: text, range: full) {
            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: match.range(at: 1))
            hide(NSRange(location: match.range.location, length: 2))
            hide(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }
        for match in Self.webLinkRegex.matches(in: text, range: full) {
            let label = match.range(at: 1), address = match.range(at: 2)
            storage.addAttributes([.foregroundColor: PlatformColor(CNColor.accentText),
                                   .underlineStyle: NSUnderlineStyle.single.rawValue], range: label)
            hide(NSRange(location: match.range.location, length: 1))
            // "](" and ")" hidden; the address stays, small and quiet, so it can be read and edited.
            storage.addAttributes([.foregroundColor: muted, .font: bodyFont((style.fontSize * 0.78).rounded())], range: address)
            hide(NSRange(location: NSMaxRange(label), length: 2))
            hide(NSRange(location: NSMaxRange(match.range) - 1, length: 1))
            if address.length > 0 {
                storage.addAttribute(.kern, value: Self.bubblePad, range: NSRange(location: NSMaxRange(label) + 1, length: 1))
            }
            if address.length > 0, let url = URL(string: ns.substring(with: address)) { storage.addAttribute(.link, value: url, range: label) }
        }

        // `code`: the code font, on a soft background, with the backticks hidden.
        for match in Self.codeRegex.matches(in: text, range: full) {
            let inner = match.range(at: 1)
            storage.addAttributes([.font: NoteFonts.font((font(at: inner.location).pointSize * 0.92).rounded(), .regular, style.codeFont),
                                   .backgroundColor: PlatformColor(CNColor.bgSubtle), .kern: 0], range: inner)
            hide(NSRange(location: match.range.location, length: 1))
            hide(NSRange(location: NSMaxRange(match.range) - 1, length: 1))
        }

        // Checklists: the "- [ ]" text is hidden and a checkbox is drawn in its place.
        for box in NoteMarkup.checkboxes(in: text) {
            storage.addAttributes([.foregroundColor: PlatformColor.clear, .cnCheckbox: box.checked, .kern: -1.0], range: box.marker)
            markers.hidden.append(box.marker)
            let rest = NSRange(location: NSMaxRange(box.marker), length: NSMaxRange(box.line) - NSMaxRange(box.marker))
            if box.checked, rest.length > 0 {
                storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: muted,
                                       .foregroundColor: PlatformColor(CNColor.textSecondary)], range: rest)
            }
        }

        // Quoted annotations ("> “…”" then "> — Source, p. 3"): drawn as a card with a color bar and a citation chip.
        // A coded live quote ("> — Live, 12:03 · #idea") also takes its code's color on the words and the tag chip,
        // and the code's symbol inside the chip.
        var codedTags: [Int: Code] = [:]
        for block in NoteMarkup.quoteBlocks(in: text) {
            let quoteLine = block.lines.first { !NoteMarkup.isCitation(ns.substring(with: $0)) }
            var code: Code?
            for line in block.lines where NoteMarkup.isCitation(ns.substring(with: line)) {
                for tag in NoteMarkup.tagRanges(in: ns.substring(with: line)).reversed() {
                    let at = NSRange(location: line.location + tag.location, length: tag.length)
                    if let c = Codebook.code(forTag: ns.substring(with: at)) { code = c; codedTags[at.location] = c; break }
                }
            }
            let color = quoteLine.flatMap { quoteColor(NoteMarkup.quoteText(ns.substring(with: $0))) } ?? code?.color
            let bar = color.map { PlatformColor($0.fill) } ?? PlatformColor(CNColor.borderStrong)
            for (i, line) in block.lines.enumerated() {
                let content = ns.substring(with: line)
                let citation = NoteMarkup.isCitation(content)
                let paragraph = (baseAttributes[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                paragraph.firstLineHeadIndent = Self.cardTextIndent
                paragraph.headIndent = Self.cardTextIndent
                paragraph.tailIndent = -Self.cardInset
                if i == 0 { paragraph.paragraphSpacingBefore = Self.cardMargin + Self.cardInset }
                // TextKit drops the space before the very first paragraph, which cut off the top of a card that
                // opens the note: make that line taller instead (the extra height sits above the text).
                if i == 0, line.location == 0 {
                    let f = citation ? bodyFont((style.fontSize * 0.78).rounded(), .medium) : bodyFont((style.fontSize * 0.94).rounded())
                    paragraph.minimumLineHeight = ceil(f.ascender - f.descender + f.leading) + Self.cardMargin + Self.cardInset
                }
                paragraph.paragraphSpacing = i == block.lines.count - 1 ? Self.cardMargin + Self.cardInset : (citation ? 0 : 4)
                // The card covers the line and its newline so the whole block reads as one card.
                let withNewline = NSRange(location: line.location, length: min(line.length + 1, ns.length - line.location))
                storage.addAttributes([.paragraphStyle: paragraph, .cnQuoteCard: bar], range: withNewline)
                if let code {
                    storage.addAttribute(.cnQuoteTint, value: PlatformColor(code.color.fill), range: withNewline)
                }
                let prefix = NSRange(location: line.location, length: citation ? 4 : min(2, line.length))
                if citation {
                    let rest = NSRange(location: NSMaxRange(prefix), length: line.length - prefix.length)
                    if rest.length > 0 {
                        // Clicking the source opens it at the quoted passage.
                        let source = ns.substring(with: rest).components(separatedBy: ", p. ").first ?? ""
                        let quoted = quoteLine.map { NoteMarkup.quoteText(ns.substring(with: $0)) } ?? ""
                        if code != nil {
                            // A coded live quote: the time is small, dark text (its #tag chip is styled below).
                            storage.addAttributes([.font: bodyFont((style.fontSize * 0.74).rounded(), .medium),
                                                   .foregroundColor: PlatformColor(CNColor.textPrimary)], range: rest)
                            // The time moves to the card's bottom right, apart from the quote; the #tag stays left.
                            let restText = ns.substring(with: rest) as NSString
                            let hash = restText.range(of: "#", options: .backwards)
                            let end = hash.location == NSNotFound ? rest.length : max(0, hash.location - 1)
                            if end > 0 {
                                let source = restText.substring(to: end)
                                let time = source.components(separatedBy: ",").last.map {
                                    $0.trimmingCharacters(in: CharacterSet(charactersIn: " ·"))
                                } ?? source
                                let timeRange = NSRange(location: rest.location, length: end)
                                hide(timeRange)
                                storage.addAttribute(.cnQuoteTime, value: time, range: timeRange)
                            }
                        } else {
                            storage.addAttributes([.font: bodyFont((style.fontSize * 0.78).rounded(), .medium),
                                                   .foregroundColor: PlatformColor(CNColor.accentText),
                                                   .cnNoteLink: Synthesis.citationLink(title: source, quote: quoted),
                                                   .cnTagBubble: PlatformColor(CNColor.accentSubtle)], range: rest)
                            storage.addAttribute(.kern, value: Self.chipRoom(code: false) + tracking,
                                                 range: NSRange(location: NSMaxRange(rest) - 1, length: 1))
                        }
                    }
                } else {
                    storage.addAttribute(.font, value: bodyFont((style.fontSize * 0.94).rounded()), range: line)
                    // A coded live quote's words link back to the caption they came from.
                    if code != nil, line.length > prefix.length, let source = block.lines.lazy.map({ ns.substring(with: $0) })
                        .first(where: NoteMarkup.isCitation)?.dropFirst(4).components(separatedBy: " · ").first {
                        storage.addAttribute(.cnLiveQuote, value: Synthesis.citationLink(title: source, quote: NoteMarkup.quoteText(content)),
                                             range: NSRange(location: NSMaxRange(prefix), length: line.length - prefix.length))
                    }
                }
                hide(prefix)
                // Keep the chip clear of the bar.
                if citation, code == nil, prefix.length > 0 {
                    storage.addAttribute(.kern, value: Self.chipRoom(code: false), range: NSRange(location: NSMaxRange(prefix) - 1, length: 1))
                }
            }
        }

        // Note links: "[[Title]]" reads as a link (brackets hidden). While the caret is in one, the brackets show.
        for link in NoteMarkup.links(in: text) {
            let editing = activeLink == link.inner
            if editing || link.inner.length == 0 {
                storage.addAttribute(.foregroundColor, value: muted, range: link.full)
                storage.addAttribute(.foregroundColor, value: PlatformColor(CNColor.accentText), range: link.inner)
                continue
            }
            let title = ns.substring(with: link.inner)
            storage.addAttributes([.foregroundColor: PlatformColor(CNColor.accentText),
                                   .underlineStyle: NSUnderlineStyle.single.rawValue,
                                   .underlineColor: PlatformColor(CNColor.accentDefault).withAlphaComponent(0.4),
                                   .cnNoteLink: title], range: link.inner)
            // Bear's "[[Title|nickname]]" reads as the nickname.
            if let bar = NoteMarkup.aliasBar(title) {
                let before = NSRange(location: link.inner.location, length: NSMaxRange(bar))
                storage.removeAttribute(.underlineStyle, range: before)
                hide(before)
            }
            hide(NSRange(location: link.full.location, length: 2))
            hide(NSRange(location: NSMaxRange(link.full) - 2, length: 2))
        }

        // Tags: plain accent text while being typed, a colored bubble once finished.
        for range in NoteMarkup.tagRanges(in: text) {
            if activeTag?.location == range.location {
                storage.addAttribute(.foregroundColor, value: PlatformColor(CNColor.accentDefault), range: range)
                continue
            }
            let color = tagColor(ns.substring(with: range))
            let code = codedTags[range.location]
            let fill = code.map { PlatformColor($0.color.fill) }
                ?? color.map { PlatformColor($0.color).withAlphaComponent(0.18) } ?? PlatformColor(CNColor.accentSubtle)
            let ink = code != nil ? PlatformColor(Color.black.opacity(0.85))
                : color == nil ? PlatformColor(CNColor.accentText) : PlatformColor(CNColor.textPrimary)
            let size = font(at: range.location).pointSize
            storage.addAttributes([.cnTagBubble: fill, .foregroundColor: ink,
                                   .font: bodyFont(size, .medium)], range: range)
            if code != nil { storage.addAttribute(.cnCodeChip, value: true, range: range) }
            // A code's chip is wider, so it gets a little more room on each side.
            let pad = Self.chipRoom(code: code != nil) + tracking
            storage.addAttribute(.kern, value: pad, range: NSRange(location: NSMaxRange(range) - 1, length: 1))
            if range.location > 0, ns.character(at: range.location - 1) != 10 {
                storage.addAttribute(.kern, value: pad, range: NSRange(location: range.location - 1, length: 1))
            } else if let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle {
                // A tag starting a line: indent the line by the chip's inner padding, so the chip's edge lines up
                // with the text above instead of being cut off.
                let indented = style.mutableCopy() as! NSMutableParagraphStyle
                indented.firstLineHeadIndent = style.firstLineHeadIndent + pad - Self.chipGap - tracking
                storage.addAttribute(.paragraphStyle, value: indented, range: ns.paragraphRange(for: range))
            }
        }
        // A table is drawn as a grid, except while the caret is in it: then its text shows, lined up, to edit.
        for table in tables {
            if availableWidth > 0, !NoteTable.contains(table, caret) { grid(table, in: storage) }
            else { layOut(table, in: storage) }
        }
        // Images ("![](image-….jpg)" alone on a line): the line is hidden and made as tall as the picture,
        // which the layout manager draws in its place.
        for found in NoteImages.images(in: text) {
            let size = NoteImages.displaySize(found.fileName, width: availableWidth > 0 ? availableWidth : 600)
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = size.height + Self.imageGap * 2
            paragraph.maximumLineHeight = size.height + Self.imageGap * 2
            storage.addAttributes([.paragraphStyle: paragraph,
                                   .cnImage: ImageDrawing(fileName: found.fileName, size: size)], range: found.line)
            hide(found.line)
        }
        return markers
    }

    /// The text of one cell, with **bold** shown as bold and tags in the accent color.
    private func cellText(_ raw: String, font: PlatformFont) -> NSAttributedString {
        let out = NSMutableAttributedString(string: raw, attributes: [.font: font, .foregroundColor: PlatformColor(CNColor.textPrimary)])
        for range in NoteMarkup.tagRanges(in: raw) {
            out.addAttribute(.foregroundColor, value: PlatformColor(CNColor.accentText), range: range)
        }
        for match in Self.boldRegex.matches(in: out.string, range: NSRange(location: 0, length: out.length)).reversed() {
            let bold = NSMutableAttributedString(attributedString: out.attributedSubstring(from: match.range(at: 1)))
            bold.addAttribute(.font, value: bodyFont(font.pointSize, .semibold), range: NSRange(location: 0, length: bold.length))
            out.replaceCharacters(in: match.range, with: bold)
        }
        for match in Self.italicRegex.matches(in: out.string, range: NSRange(location: 0, length: out.length)).reversed() {
            let italic = NSMutableAttributedString(attributedString: out.attributedSubstring(from: match.range(at: 1)))
            let current = italic.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont ?? font
            italic.addAttribute(.font, value: NoteFonts.italic(current), range: NSRange(location: 0, length: italic.length))
            out.replaceCharacters(in: match.range, with: italic)
        }
        for link in NoteMarkup.links(in: out.string).reversed() where link.inner.length > 0 {
            let title = (out.string as NSString).substring(with: link.inner)
            let shown = NoteMarkup.aliasBar(title).map { (title as NSString).substring(from: NSMaxRange($0)) } ?? title
            out.replaceCharacters(in: link.full, with: NSAttributedString(string: shown, attributes: [
                .font: font, .foregroundColor: PlatformColor(CNColor.accentText),
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: PlatformColor(CNColor.accentDefault).withAlphaComponent(0.4), .cnNoteLink: title]))
        }
        return out
    }

    /// Fit the table into the text column (long cells wrap inside their column) and hand each row to the layout
    /// manager to draw. The row's own text is made tiny and invisible; its line is as tall as the drawn row.
    private func grid(_ table: NoteTable.Block, in storage: NSTextStorage) {
        let ns = storage.string as NSString
        let size = (style.fontSize * 0.88).rounded()
        let body = bodyFont(size), header = bodyFont(size, .semibold)
        let padX = TableRowDrawing.padX, padY = TableRowDrawing.padY
        let rows: [(line: NSRange, cells: [String], separator: Bool)] = table.lines.map { line in
            let text = ns.substring(with: line)
            return (line, NoteTable.cells(in: text), NoteTable.isSeparator(text))
        }
        let columns = rows.filter { !$0.separator }.map(\.cells.count).max() ?? 0
        guard columns > 0 else { return }
        let headerRow = table.separator == 1 ? 0 : nil
        let texts: [[NSAttributedString]] = rows.enumerated().map { i, row in
            (0..<columns).map { c in cellText(c < row.cells.count ? row.cells[c] : "", font: i == headerRow ? header : body) }
        }

        // Natural width: each column as wide as its longest cell. Too wide → share the space out, giving
        // narrow columns what they need and the rest in proportion to their length.
        var natural = Array(repeating: CGFloat(0), count: columns)
        for (i, row) in texts.enumerated() where !rows[i].separator {
            for (c, cell) in row.enumerated() { natural[c] = max(natural[c], ceil(cell.size().width) + padX * 2) }
        }
        let available = availableWidth - 2
        var widths = natural
        if natural.reduce(0, +) > available {
            var remaining = available
            var open = Set(0..<columns)
            while !open.isEmpty {
                let share = remaining / CGFloat(open.count)
                let fits = open.filter { natural[$0] <= share }
                if fits.isEmpty {
                    let total = open.map { natural[$0] }.reduce(0, +)
                    for c in open { widths[c] = max(56, (remaining * natural[c] / total).rounded(.down)) }
                    break
                }
                for c in fits { widths[c] = natural[c]; remaining -= natural[c]; open.remove(c) }
            }
        }
        var x: CGFloat = 0
        var frames: [(x: CGFloat, width: CGFloat)] = []
        for w in widths { frames.append((x, w)); x += w }

        for (i, row) in rows.enumerated() {
            var height: CGFloat = 1
            if !row.separator {
                height = texts[i].enumerated().map { c, cell in
                    ceil(cell.boundingRect(with: CGSize(width: max(1, widths[c] - padX * 2), height: .greatestFiniteMagnitude),
                                           options: [.usesLineFragmentOrigin], context: nil).height)
                }.max() ?? 0
                height += padY * 2
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = height
            paragraph.maximumLineHeight = height
            paragraph.lineBreakMode = .byClipping
            if i == 0 { paragraph.paragraphSpacingBefore = 8 }
            if i == rows.count - 1 { paragraph.paragraphSpacing = 12 }
            var attrs: [NSAttributedString.Key: Any] = [.font: NoteFonts.rounded(1), .foregroundColor: PlatformColor.clear,
                                                        .kern: 0, .paragraphStyle: paragraph]
            // The newline too, so the paragraph style covers the whole line.
            let withNewline = NSRange(location: row.line.location, length: min(row.line.length + 1, ns.length - row.line.location))
            storage.setAttributes(attrs, range: withNewline)
            if !row.separator, row.line.length > 0 {
                attrs[.cnTableRow] = TableRowDrawing(cells: texts[i], columns: frames, height: height, isHeader: i == headerRow)
                storage.addAttribute(.cnTableRow, value: attrs[.cnTableRow]!, range: row.line)
            }
        }
    }

    /// Line up a table's columns: space is added before each "|" so it sits at the same place on every row.
    /// The "| --- |" row becomes a thin rule under the header.
    private func layOut(_ table: NoteTable.Block, in storage: NSTextStorage) {
        let ns = storage.string as NSString
        let rule = PlatformColor(CNColor.borderStrong)
        let gap: CGFloat = 14
        let rows = table.lines.map { ns.substring(with: $0) }
        let pipes = rows.map(NoteTable.pipes)
        let isSeparator = rows.map(NoteTable.isSeparator)

        // Separator row: tiny, invisible text with a line through it.
        for (i, line) in table.lines.enumerated() where isSeparator[i] {
            let paragraph = (baseAttributes[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
            paragraph.lineSpacing = 0
            paragraph.maximumLineHeight = 6
            storage.addAttributes([.font: NoteFonts.rounded(4), .foregroundColor: PlatformColor.clear,
                                   .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: rule,
                                   .paragraphStyle: paragraph], range: line)
        }
        // Pipes read as column lines.
        for (i, line) in table.lines.enumerated() where !isSeparator[i] {
            for p in pipes[i] { storage.addAttribute(.foregroundColor, value: rule, range: NSRange(location: line.location + p, length: 1)) }
        }

        // Width of each cell (from one "|" to the next), as drawn.
        func width(_ range: NSRange) -> CGFloat {
            range.length > 0 ? ceil(storage.attributedSubstring(from: range).size().width) : 0
        }
        var columnWidths: [Int: CGFloat] = [:]
        var cells: [[(range: NSRange, width: CGFloat)]] = []
        for (i, line) in table.lines.enumerated() {
            var row: [(NSRange, CGFloat)] = []
            for (c, p) in pipes[i].enumerated().dropLast() {
                let r = NSRange(location: line.location + p + 1, length: pipes[i][c + 1] - p - 1)
                let w = width(r)
                row.append((r, w))
                if !isSeparator[i] { columnWidths[c] = max(columnWidths[c] ?? 0, w) }
            }
            cells.append(row)
        }
        for (i, row) in cells.enumerated() {
            for (c, cell) in row.enumerated() {
                let pad = (columnWidths[c] ?? 0) + gap - cell.width
                guard pad > 0 else { continue }
                // The space goes on the character just before the next "|".
                let last = cell.range.length > 0 ? NSMaxRange(cell.range) - 1 : cell.range.location - 1
                guard last >= table.lines[i].location else { continue }
                let existing = storage.attribute(.kern, at: last, effectiveRange: nil) as? CGFloat ?? 0
                storage.addAttribute(.kern, value: existing + pad, range: NSRange(location: last, length: 1))
            }
        }
    }
}

// MARK: - Drawing (bubbles + checkboxes)

final class NoteLayoutManager: NSLayoutManager {
    /// Tag bubbles popping in: tag location → animation start time.
    var bubbleAnimations: [Int: CFTimeInterval] = [:]
    static let bubbleDuration: CFTimeInterval = 0.45

    private static var context: CGContext? {
        #if os(macOS)
        NSGraphicsContext.current?.cgContext
        #else
        UIGraphicsGetCurrentContext()
        #endif
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        if let storage = textStorage, let ctx = Self.context {
            let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
            drawQuoteCards(in: storage, chars: chars, origin: origin, ctx: ctx)
            drawTables(in: storage, chars: chars, origin: origin, ctx: ctx)
            drawImages(in: storage, chars: chars, origin: origin, ctx: ctx)
            let now = CACurrentMediaTime()
            storage.enumerateAttribute(.cnTagBubble, in: chars) { value, range, _ in
                guard let fill = value as? PlatformColor else { return }
                var scale: CGFloat = 1, alpha: CGFloat = 1
                if let start = bubbleAnimations[range.location] {
                    // A quick spring: grows from 55%, overshoots a little, settles.
                    let p = min(1, CGFloat((now - start) / Self.bubbleDuration))
                    scale = 0.55 + 0.45 * (1 - exp(-6 * p) * cos(9 * p))
                    alpha = min(1, p * 2.5)
                }
                // A code's #tag chip is a little bigger than a plain tag's.
                let isCode = storage.attribute(.cnCodeChip, at: range.location, effectiveRange: nil) != nil
                let grow = isCode ? NoteStyler.codeChipGrow : CGSize(width: 0, height: NoteStyler.tagChipGrow)
                let inner = NoteStyler.chipInner + grow.width / 2
                let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? PlatformFont ?? NoteFonts.rounded(17)
                for text in textRects(forCharacterRange: range) {
                    // The text's box ends after its last letter's kerning (inner padding + gap): the chip stops
                    // the gap short of it, and starts `inner` before the first letter. Vertically the chip is
                    // centered on the letters (halfway up to the cap height), not on the font's whole line.
                    let height = text.height + 4 + grow.height
                    let center = text.minY + font.ascender - font.capHeight / 2
                    let r = CGRect(x: text.minX - inner, y: center - height / 2,
                                   width: text.width + inner - NoteStyler.chipGap, height: height)
                        .offsetBy(dx: origin.x, dy: origin.y)
                    ctx.saveGState()
                    ctx.translateBy(x: r.midX, y: r.midY)
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: -r.midX, y: -r.midY)
                    ctx.setAlpha(alpha)
                    ctx.addPath(CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil))
                    ctx.setFillColor(fill.cgColor)
                    ctx.fillPath()
                    ctx.restoreGState()
                }
            }
            storage.enumerateAttribute(.cnCheckbox, in: chars) { value, range, _ in
                guard let checked = value as? Bool, let box = checkboxRect(forMarker: range) else { return }
                drawCheckbox(box.offsetBy(dx: origin.x, dy: origin.y), checked: checked, in: ctx)
            }
        }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    /// One card per run of quote lines: surface fill, border and the highlight's color bar.
    private func drawTables(in storage: NSTextStorage, chars: NSRange, origin: CGPoint, ctx: CGContext) {
        guard let container = textContainers.first else { return }
        let border = PlatformColor(CNColor.borderDefault)
        storage.enumerateAttribute(.cnTableRow, in: chars) { value, range, _ in
            guard let row = value as? TableRowDrawing, range.length > 0 else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let used = lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let frag = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            // The row sits at the bottom of its line (space before a paragraph comes first).
            let top = max(frag.minY, used.maxY - row.height)
            let left = container.lineFragmentPadding + origin.x + 1
            let width = row.columns.last.map { $0.x + $0.width } ?? 0
            let box = CGRect(x: left, y: top + origin.y, width: width, height: row.height)
            ctx.saveGState()
            if row.isHeader {
                ctx.setFillColor(PlatformColor(CNColor.bgSurface).cgColor)
                ctx.fill(box)
            }
            // A row being revealed (opened from a tag's passages or a quote) is highlighted like other text.
            if let highlight = storage.attribute(.backgroundColor, at: range.location, effectiveRange: nil) as? PlatformColor {
                ctx.setFillColor(highlight.cgColor)
                ctx.fill(box)
            }
            ctx.setStrokeColor(border.cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(box.insetBy(dx: 0.5, dy: 0))
            for column in row.columns.dropFirst() {
                ctx.move(to: CGPoint(x: left + column.x + 0.5, y: box.minY))
                ctx.addLine(to: CGPoint(x: left + column.x + 0.5, y: box.maxY))
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// The note link at a point (text container coordinates) in a drawn table's cells.
    func tableLink(at point: CGPoint) -> String? {
        guard let storage = textStorage else { return nil }
        var found: String?
        storage.enumerateAttribute(.cnTableRow, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            guard let row = value as? TableRowDrawing, range.length > 0,
                  let box = tableRowBox(row, at: range.location, origin: .zero), box.contains(point) else { return }
            stop.pointee = true
            for (cell, column) in zip(row.cells, row.columns) {
                let text = CGRect(x: box.minX + column.x + TableRowDrawing.padX, y: box.minY + TableRowDrawing.padY,
                                  width: column.width - TableRowDrawing.padX * 2, height: row.height)
                guard point.x >= text.minX - 4, point.x <= text.maxX + 4, cell.length > 0 else { continue }
                // Lay the cell out as it's drawn, to see which letter is under the point.
                let copy = NSTextStorage(attributedString: cell)
                let manager = NSLayoutManager()
                let container = NSTextContainer(size: CGSize(width: max(1, text.width), height: .greatestFiniteMagnitude))
                container.lineFragmentPadding = 0
                manager.addTextContainer(container)
                copy.addLayoutManager(manager)
                manager.ensureLayout(for: container)
                let p = CGPoint(x: point.x - text.minX, y: point.y - text.minY)
                copy.enumerateAttribute(.cnNoteLink, in: NSRange(location: 0, length: copy.length)) { value, linkRange, done in
                    guard let title = value as? String else { return }
                    let glyphs = manager.glyphRange(forCharacterRange: linkRange, actualCharacterRange: nil)
                    manager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                    in: container) { rect, _ in
                        if rect.insetBy(dx: -4, dy: -4).contains(p) { found = title }
                    }
                    if found != nil { done.pointee = true }
                }
            }
        }
        return found
    }

    /// Where a table row is drawn (text container coordinates plus `origin`).
    private func tableRowBox(_ row: TableRowDrawing, at location: Int, origin: CGPoint) -> CGRect? {
        guard let container = textContainers.first else { return nil }
        let glyph = glyphIndexForCharacter(at: location)
        let used = lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let frag = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let left = container.lineFragmentPadding + origin.x + 1
        let width = row.columns.last.map { $0.x + $0.width } ?? 0
        return CGRect(x: left, y: max(frag.minY, used.maxY - row.height) + origin.y, width: width, height: row.height)
    }

    // Cell text is drawn with the glyphs, after every background (a reveal highlight included), so nothing covers it.
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.cnTableRow, in: chars) { value, range, _ in
            guard let row = value as? TableRowDrawing, range.length > 0,
                  let box = tableRowBox(row, at: range.location, origin: origin) else { return }
            for (cell, column) in zip(row.cells, row.columns) {
                let rect = CGRect(x: box.minX + column.x + TableRowDrawing.padX, y: box.minY + TableRowDrawing.padY,
                                  width: column.width - TableRowDrawing.padX * 2, height: row.height - TableRowDrawing.padY * 2 + 2)
                cell.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
        }
    }

    private func drawQuoteCards(in storage: NSTextStorage, chars: NSRange, origin: CGPoint, ctx: CGContext) {
        guard let container = textContainers.first else { return }
        // Widen to whole cards so a partly visible card still draws its full outline.
        var start = chars.location, end = NSMaxRange(chars)
        var r = NSRange()
        if start < storage.length, storage.attribute(.cnQuoteCard, at: start, longestEffectiveRange: &r,
                                                       in: NSRange(location: 0, length: storage.length)) != nil { start = r.location }
        if end > 0, end <= storage.length, storage.attribute(.cnQuoteCard, at: end - 1, longestEffectiveRange: &r,
                                                              in: NSRange(location: 0, length: storage.length)) != nil { end = NSMaxRange(r) }
        storage.enumerateAttribute(.cnQuoteCard, in: NSRange(location: start, length: end - start)) { value, range, _ in
            guard let bar = value as? PlatformColor else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var box = CGRect.null
            enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in box = box.union(rect) }
            guard !box.isNull else { return }
            // TextKit adds no spacing after the last paragraph of the text: a card at the very end gets its bottom back.
            if NSMaxRange(range) == storage.length, (storage.string as NSString).character(at: storage.length - 1) != 10 {
                box.size.height += NoteStyler.cardMargin + NoteStyler.cardInset
            }
            let m = NoteStyler.cardMargin
            let card = CGRect(x: box.minX + container.lineFragmentPadding - 2, y: box.minY + m,
                              width: container.size.width - container.lineFragmentPadding * 2 + 4, height: box.height - m * 2)
                .offsetBy(dx: origin.x, dy: origin.y)
            guard card.height > 0, card.width > 0 else { return }
            ctx.saveGState()
            let path = CGPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 10, cornerHeight: 10, transform: nil)
            // A coded quote's card is outlined in its code's color, with a bar to match.
            let tint = storage.attribute(.cnQuoteTint, at: range.location, effectiveRange: nil) as? PlatformColor
            ctx.addPath(path)
            ctx.setFillColor(PlatformColor(CNColor.bgSurface).cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor((tint ?? PlatformColor(CNColor.borderDefault)).cgColor)
            ctx.setLineWidth(tint == nil ? 1 : 1.5)
            ctx.strokePath()
            // A coded quote's time, small and dark at the bottom right, level with its #tag line.
            storage.enumerateAttribute(.cnQuoteTime, in: range) { value, timeRange, stop in
                guard let time = value as? String, let line = self.textRects(forCharacterRange: timeRange).last else { return }
                let font = storage.attribute(.font, at: timeRange.location, effectiveRange: nil) as? PlatformFont ?? NoteFonts.rounded(12)
                let text = NSAttributedString(string: time, attributes: [.font: font,
                                                                         .foregroundColor: PlatformColor(CNColor.textSecondary)])
                let size = text.size()
                let y = line.offsetBy(dx: origin.x, dy: origin.y).midY - size.height / 2
                text.draw(at: CGPoint(x: card.maxX - NoteStyler.cardInset - size.width, y: y))
                stop.pointee = true
            }
            let barRect = CGRect(x: card.minX + NoteStyler.cardInset, y: card.minY + NoteStyler.cardInset,
                                 width: 3, height: card.height - NoteStyler.cardInset * 2)
            ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
            ctx.setFillColor(bar.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    /// Where the text of `range` sits, one rect per line: glyph bounds across, the font's height down.
    func textRects(forCharacterRange range: NSRange) -> [CGRect] {
        guard let storage = textStorage, let container = textContainers.first else { return [] }
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rects: [CGRect] = []
        enumerateLineFragments(forGlyphRange: glyphs) { lineRect, _, _, lineGlyphs, _ in
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            guard part.length > 0 else { return }
            let bounds = self.boundingRect(forGlyphRange: part, in: container)
            let font = storage.attribute(.font, at: self.characterIndexForGlyph(at: part.location), effectiveRange: nil)
                as? PlatformFont ?? NoteFonts.rounded(17)
            let baseline = lineRect.minY + self.location(forGlyphAt: part.location).y
            rects.append(CGRect(x: bounds.minX, y: baseline - font.ascender, width: bounds.width,
                                height: font.ascender - font.descender))
        }
        return rects
    }

    func checkboxRect(forMarker marker: NSRange) -> CGRect? {
        guard let storage = textStorage, marker.location < storage.length,
              let text = textRects(forCharacterRange: marker).first else { return nil }
        let font = storage.attribute(.font, at: marker.location, effectiveRange: nil) as? PlatformFont ?? NoteFonts.rounded(17)
        let size = (font.pointSize * 0.95).rounded()
        let centerY = text.minY + font.ascender - font.capHeight / 2
        return CGRect(x: text.minX + 1, y: (centerY - size / 2).rounded(), width: size, height: size)
    }

    /// The image that's selected (L5): drawn with an accent border.
    var selectedImage: String?

    /// Where an image line's picture sits (text container coordinates).
    func imageRect(forLine range: NSRange, size: CGSize) -> CGRect? {
        guard let container = textContainers.first else { return nil }
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        let line = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        return CGRect(x: line.minX + container.lineFragmentPadding, y: line.minY + NoteStyler.imageGap,
                      width: size.width, height: size.height)
    }

    /// Image hit areas (text container coordinates).
    func imageHits() -> [(rect: CGRect, fileName: String)] {
        guard let storage = textStorage, let container = textContainers.first else { return [] }
        ensureLayout(for: container)
        var hits: [(CGRect, String)] = []
        storage.enumerateAttribute(.cnImage, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let image = value as? ImageDrawing, let rect = imageRect(forLine: range, size: image.size) {
                hits.append((rect, image.fileName))
            }
        }
        return hits
    }

    private func drawImages(in storage: NSTextStorage, chars: NSRange, origin: CGPoint, ctx: CGContext) {
        storage.enumerateAttribute(.cnImage, in: chars) { value, range, _ in
            guard let drawing = value as? ImageDrawing,
                  let rect = imageRect(forLine: range, size: drawing.size)?.offsetBy(dx: origin.x, dy: origin.y) else { return }
            let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.saveGState()
            if let image = NoteImages.image(drawing.fileName) {
                ctx.addPath(path)
                ctx.clip()
                #if os(macOS)
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                #else
                image.draw(in: rect)
                #endif
                ctx.resetClip()
                ctx.addPath(path)
                ctx.setStrokeColor(PlatformColor(CNColor.borderDefault).cgColor)
                ctx.setLineWidth(1)
                ctx.strokePath()
            } else {
                // The file is gone (L5 failed state): a quiet card that says so.
                ctx.addPath(path)
                ctx.setFillColor(PlatformColor(CNColor.bgSunken).cgColor)
                ctx.fillPath()
                ctx.addPath(path)
                ctx.setStrokeColor(PlatformColor(CNColor.errorText).withAlphaComponent(0.45).cgColor)
                ctx.setLineWidth(1)
                ctx.strokePath()
                let label = NSAttributedString(string: "Picture isn’t on this device", attributes: [
                    .font: NoteFonts.rounded(14), .foregroundColor: PlatformColor(CNColor.errorText)])
                let size = label.size()
                label.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            }
            if selectedImage == drawing.fileName {
                ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: -1.5, dy: -1.5), cornerWidth: 11.5, cornerHeight: 11.5, transform: nil))
                ctx.setStrokeColor(PlatformColor(CNColor.accentDefault).cgColor)
                ctx.setLineWidth(3)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }

    /// Checkbox hit areas (text container coordinates) and the marker each one toggles.
    func checkboxHits() -> [(rect: CGRect, marker: Int)] {
        guard let storage = textStorage, let container = textContainers.first else { return [] }
        ensureLayout(for: container)
        var hits: [(CGRect, Int)] = []
        storage.enumerateAttribute(.cnCheckbox, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value is Bool, let rect = checkboxRect(forMarker: range) { hits.append((rect, range.location)) }
        }
        return hits
    }

    private func drawCheckbox(_ r: CGRect, checked: Bool, in ctx: CGContext) {
        let box = CGPath(roundedRect: r.insetBy(dx: 0.75, dy: 0.75), cornerWidth: r.width * 0.28,
                         cornerHeight: r.width * 0.28, transform: nil)
        ctx.saveGState()
        if checked {
            ctx.addPath(box)
            ctx.setFillColor(PlatformColor(CNColor.accentDefault).cgColor)
            ctx.fillPath()
            let check = CGMutablePath()
            check.move(to: CGPoint(x: r.minX + r.width * 0.27, y: r.minY + r.height * 0.52))
            check.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.69))
            check.addLine(to: CGPoint(x: r.minX + r.width * 0.75, y: r.minY + r.height * 0.33))
            ctx.addPath(check)
            ctx.setStrokeColor(PlatformColor(CNColor.textInverse).cgColor)
            ctx.setLineWidth(max(1.5, r.width * 0.12))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        } else {
            ctx.addPath(box)
            ctx.setStrokeColor(PlatformColor(CNColor.textTertiary).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }
}

/// What the layout manager draws for an image line.
final class ImageDrawing: NSObject {
    let fileName: String
    let size: CGSize
    init(fileName: String, size: CGSize) { self.fileName = fileName; self.size = size }
    override func isEqual(_ object: Any?) -> Bool {
        (object as? ImageDrawing).map { $0.fileName == fileName && $0.size == size } ?? false
    }
    override var hash: Int { fileName.hashValue }
}

// MARK: - Platform text views

#if os(macOS)
final class NoteNSTextView: NSTextView {
    /// Tag chips are taller than their line: a redraw always covers a little above and below, so redrawing
    /// one line (the caret blinking, typing) never paints over the edge of a chip on the line next to it.
    private static let chipBleed: CGFloat = 8

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect.insetBy(dx: 0, dy: -Self.chipBleed))
    }

    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        super.setNeedsDisplay(rect.insetBy(dx: 0, dy: -Self.chipBleed), avoidAdditionalLayout: flag)
    }

    let noteLayout: NoteLayoutManager
    private let storageRef: NSTextStorage
    var onCheckbox: ((Int) -> Void)?
    var onLink: ((String) -> Void)?
    /// A coded live quote clicked `liveQuoteClicks` times.
    var onLiveQuote: ((String) -> Void)?
    var liveQuoteClicks = 2
    var onQuoteCard: ((QuoteCardClick) -> Void)?
    /// A card pressed, waiting for the button to come up.
    private var pressedCard: (range: NSRange, link: String?)?
    var onImage: ((String) -> Void)?
    var onPasteImage: ((Data) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    var onPDFTargeted: ((Bool) -> Void)?
    var onPDFDrop: (([URL]) -> Void)?

    init() {
        let storage = NSTextStorage()
        let layout = NoteLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storageRef = storage
        noteLayout = layout
        super.init(frame: .zero, textContainer: container)
        updateDragTypeRegistration()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let origin = textContainerOrigin
        if let hit = noteLayout.checkboxHits().first(where: {
            $0.rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -6, dy: -6).contains(point)
        }) {
            onCheckbox?(hit.marker)
            return
        }
        // A coded live quote isn't editable: clicks anywhere on its card never place the caret there.
        if let card = liveQuoteCard(at: point) {
            if onQuoteCard != nil { pressedCard = card; return }
            if event.clickCount == liveQuoteClicks, let link = card.link { onLiveQuote?(link) }
            return
        }
        if event.clickCount == 1, let title = link(at: point) {
            onLink?(title)
            return
        }
        if let hit = noteLayout.imageHits().first(where: { $0.rect.offsetBy(dx: origin.x, dy: origin.y).contains(point) }) {
            onImage?(hit.fileName)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let card = pressedCard else { return super.mouseUp(with: event) }
        pressedCard = nil
        let box = cardBox(card.range).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        guard let clip = enclosingScrollView?.contentView else { return }
        let r = convert(box, to: clip).offsetBy(dx: -clip.bounds.minX, dy: -clip.bounds.minY)
        onQuoteCard?(QuoteCardClick(range: card.range, link: card.link, rect: r))
    }

    /// The note link under a point, if the point is on its text.
    func link(at point: NSPoint, key: NSAttributedString.Key = .cnNoteLink) -> String? {
        guard let storage = textStorage, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        if key == .cnNoteLink, let title = noteLayout.tableLink(at: p) { return title }
        var fraction: CGFloat = 0
        let glyph = noteLayout.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: &fraction)
        guard noteLayout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).insetBy(dx: -2, dy: -2).contains(p) else { return nil }
        let index = noteLayout.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return nil }
        return storage.attribute(key, at: index, effectiveRange: nil) as? String
    }

    /// The coded live quote card under a point (anywhere on it), and its link back to its caption.
    func liveQuoteCard(at point: NSPoint) -> (range: NSRange, link: String?)? {
        guard let storage = textStorage else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        for card in LiveQuote.lockedRanges(in: storage.string) where cardBox(card).contains(p) {
            var link: String?
            storage.enumerateAttribute(.cnLiveQuote, in: card) { value, _, stop in
                if let value = value as? String { link = value; stop.pointee = true }
            }
            return (card, link)
        }
        return nil
    }

    /// A card's area in text-container coordinates, exactly as drawn (its lines minus the margins around it).
    private func cardBox(_ card: NSRange) -> CGRect {
        let glyphs = noteLayout.glyphRange(forCharacterRange: card, actualCharacterRange: nil)
        var box = CGRect.null
        noteLayout.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in box = box.union(rect) }
        guard !box.isNull else { return box }
        return box.insetBy(dx: 0, dy: NoteStyler.cardMargin)
    }

    /// Over a coded quote: an arrow (a pointing hand in a live session, where one click jumps to the caption),
    /// never the text I-beam, since it can't be typed in.
    private var liveQuoteCursor: NSCursor { liveQuoteClicks == 1 ? .pointingHand : .arrow }

    private var moveTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if moveTracking == nil {
            let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
            addTrackingArea(area)
            moveTracking = area
        }
    }

    override func mouseMoved(with event: NSEvent) {
        if liveQuoteCard(at: convert(event.locationInWindow, from: nil)) != nil {
            liveQuoteCursor.set()
            return
        }
        super.mouseMoved(with: event)
    }

    /// NSTextView also sets the I-beam from its own cursor updates (entering the view, scrolling, its text
    /// tracking areas): over a coded quote card, ours wins there too.
    override func cursorUpdate(with event: NSEvent) {
        if liveQuoteCard(at: convert(event.locationInWindow, from: nil)) != nil {
            liveQuoteCursor.set()
            return
        }
        super.cursorUpdate(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let storage = textStorage, let container = textContainer else { return }
        for card in LiveQuote.lockedRanges(in: storage.string) {
            let box = cardBox(card)
            if !box.isNull { addCursorRect(box.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y), cursor: liveQuoteCursor) }
        }
        storage.enumerateAttribute(.cnNoteLink, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil else { return }
            let glyphs = self.noteLayout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let origin = self.textContainerOrigin
            self.noteLayout.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                    in: container) { rect, _ in
                self.addCursorRect(rect.offsetBy(dx: origin.x, dy: origin.y), cursor: .pointingHand)
            }
        }
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChange?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
    }

    // Pasting keeps the copied text's shape: headings, lists and tables become the note's Markdown.
    override func paste(_ sender: Any?) {
        if let image = PasteboardReader.imageData(), let onPasteImage { return onPasteImage(image) }
        guard let markdown = PasteboardReader.markdown() else { return super.paste(sender) }
        insertText(markdown, replacementRange: selectedRange())
    }

    var onWidthChange: (() -> Void)?
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onWidthChange?()
    }

    override func copy(_ sender: Any?) { super.copy(sender); PasteboardReader.noteDidCopy() }
    override func cut(_ sender: Any?) { super.cut(sender); PasteboardReader.noteDidCopy() }

    // PDFs dragged onto the text are added to the note; everything else drops as usual.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        var types = super.acceptableDragTypes
        if !types.contains(.fileURL) { types.append(.fileURL) }
        return types
    }

    private func pdfURLs(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension.lowercased() == "pdf" }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if !pdfURLs(sender).isEmpty { onPDFTargeted?(true); return .copy }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if !pdfURLs(sender).isEmpty { return .copy }
        return super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onPDFTargeted?(false)
        super.draggingExited(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = pdfURLs(sender)
        guard !urls.isEmpty else { return super.performDragOperation(sender) }
        onPDFTargeted?(false)
        onPDFDrop?(urls)
        return true
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onPDFTargeted?(false)
        super.draggingEnded(sender)
    }
}
#else
final class NoteUITextView: UITextView {
    /// Delete at the very start of the text: move up into the title.
    var onExitTop: (() -> Void)?
    /// ↑ / ↓ on a hardware keyboard while suggestions show (true if taken).
    var onArrow: ((Int) -> Bool)?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let key = presses.first?.key, let onArrow {
            let delta = key.keyCode == .keyboardUpArrow ? -1 : key.keyCode == .keyboardDownArrow ? 1 : 0
            if delta != 0, onArrow(delta) { return }
        }
        super.pressesBegan(presses, with: event)
    }

    override func deleteBackward() {
        if let onExitTop, selectedRange == NSRange(location: 0, length: 0) { onExitTop(); return }
        super.deleteBackward()
    }

    let noteLayout: NoteLayoutManager
    private let storageRef: NSTextStorage
    /// The note's edit history; see EditHistory.swift.
    var historyUndoManager: UndoManager?
    override var undoManager: UndoManager? { historyUndoManager ?? super.undoManager }
    var onPasteImage: ((Data) -> Void)?

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), onPasteImage != nil, PasteboardReader.imageData() != nil { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    init() {
        let storage = NSTextStorage()
        let layout = NoteLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storageRef = storage
        noteLayout = layout
        super.init(frame: .zero, textContainer: container)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // Pasting keeps the copied text's shape: headings, lists and tables become the note's Markdown.
    override func paste(_ sender: Any?) {
        if let image = PasteboardReader.imageData(), let onPasteImage { return onPasteImage(image) }
        guard let markdown = PasteboardReader.markdown(), let range = selectedTextRange else { return super.paste(sender) }
        replace(range, withText: markdown)
    }

    var onWidthChange: (() -> Void)?
    private var lastBoundsWidth: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != lastBoundsWidth {
            lastBoundsWidth = bounds.width
            onWidthChange?()
        }
    }

    override func copy(_ sender: Any?) { super.copy(sender); PasteboardReader.noteDidCopy() }
    override func cut(_ sender: Any?) { super.cut(sender); PasteboardReader.noteDidCopy() }
}
#endif

// MARK: - SwiftUI wrapper

@MainActor
/// What's being typed that can be completed: a #tag or a [[link]] title.
struct Autocomplete: Equatable {
    enum Kind { case tag, link }
    var kind: Kind
    /// "#cla" for a tag (with the #), the title so far for a link.
    var query: String
    /// The caret, in the text view's visible coordinates (top-left origin).
    var caret: CGRect
}

/// A formatting command in the text's right-click menu, with the shortcut shown next to it.
struct TextMenuItem {
    var title: String
    var symbol: String
    var combo: KeyCombo?
    var tool: EditorTool
}

extension NoteTextView {
    /// Where the first line of text starts inside the view (for placeholders laid over it).
    #if os(macOS)
    static let textOrigin = CGPoint(x: 9, y: 12)
    #else
    static let textOrigin = CGPoint(x: 9, y: 8)
    #endif
}

struct QuoteCardClick: Equatable {
    var range: NSRange
    var link: String?
    var rect: CGRect
}

struct NoteTextView {
    var text: String
    @Binding var selection: NSRange
    /// Bump to put the caret in the text view.
    var focusToken: Int
    /// Scroll to this passage and highlight it for a moment.
    var reveal: TextReveal? = nil
    /// Undo/redo for ⌘Z, the keyboard's undo key and shake (the editor's history, not the text view's own).
    var undoManager: UndoManager? = nil
    var style: NoteTextStyle
    var tagColor: (String) -> TagColor?
    /// Highlight color for a quoted annotation's text (draws the card's bar).
    var quoteColor: (String) -> HighlightColor? = { _ in nil }
    var onChange: (String) -> Void
    var onFocusChange: (Bool) -> Void = { _ in }
    var onPDFTargeted: (Bool) -> Void = { _ in }
    var onDropPDFProviders: ([NSItemProvider]) -> Void = { _ in }
    var onDropPDFFiles: ([URL]) -> Void = { _ in }
    /// Right-click menu: after Cut / Copy / Paste, these commands (the same ones the keyboard offers).
    var formatMenu: [TextMenuItem] = []
    var onTool: (EditorTool) -> Void = { _ in }
    /// A tag or link being typed, with where the caret is (for the suggestion pop-up), or nil.
    var onAutocomplete: (Autocomplete?) -> Void = { _ in }
    /// Tab (or Return in a link) while suggestions show; true if the editor completed it.
    var onAutocompleteAccept: () -> Bool = { false }
    /// ↑ / ↓ while suggestions show: move the highlighted one by -1 / +1. True if the pop-up took the key.
    var onAutocompleteMove: (Int) -> Bool = { _ in false }
    /// Return while a tag is being typed: true if a suggestion picked with the arrow keys was accepted.
    var onAutocompleteReturn: () -> Bool = { false }
    /// A link was clicked or tapped.
    var onOpenLink: (String) -> Void = { _ in }
    /// Coded live quotes: clicking their words this many times (1 in a live session, 2 elsewhere) calls
    /// `onLiveQuote` with the quote's link back to its caption.
    var liveQuoteClicks = 2
    var onLiveQuote: (String) -> Void = { _ in }
    /// Set to give a coded quote card its own menu: called when a click or tap on the card is released, with the
    /// card's text range, its link, and where it is in the visible text (this view's coordinates).
    var onQuoteCard: ((QuoteCardClick) -> Void)? = nil
    /// The title sits above the text like its first line: ↑ on the first line, or Delete at the very start,
    /// moves up into it.
    var onExitTop: (() -> Void)? = nil
    /// L5: the selected image (drawn with an accent border), and taps on images (nil: the caret moved away).
    var selectedImage: String? = nil
    var onImage: (String?) -> Void = { _ in }
    /// A picture was pasted.
    var onPasteImage: (Data) -> Void = { _ in }

    @MainActor func makeCoordinator() -> NoteTextCoordinator { NoteTextCoordinator(self) }
}

#if os(macOS)
extension NoteTextView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        let tv = NoteNSTextView()
        tv.delegate = c
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        // Room around the text for tag chips, whose padding reaches past the letters (sides and bottom).
        tv.textContainerInset = NSSize(width: 4, height: 12)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.setAccessibilityLabel("Note text")
        tv.onCheckbox = { [weak c] marker in c?.toggleCheckbox(at: marker) }
        tv.onLink = { [weak c] title in c?.parent.onOpenLink(title) }
        tv.onLiveQuote = { [weak c] quote in c?.parent.onLiveQuote(quote) }
        tv.onImage = { [weak c] name in c?.parent.onImage(name) }
        tv.onPasteImage = { [weak c] data in c?.parent.onPasteImage(data) }
        tv.onFocusChange = { [weak c] focused in c?.focusChanged(focused) }
        tv.onPDFTargeted = { [weak c] targeted in c?.setPDFTargeted(targeted) }
        tv.onPDFDrop = { [weak c] urls in c?.parent.onDropPDFFiles(urls) }
        tv.onWidthChange = { [weak c] in DispatchQueue.main.async { c?.widthChanged() } }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 96, right: 0)
        scroll.documentView = tv
        c.textView = tv
        c.update(from: self)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.update(from: self) }
}
#else
extension NoteTextView: UIViewRepresentable {
    func makeUIView(context: Context) -> NoteUITextView {
        let c = context.coordinator
        let tv = NoteUITextView()
        tv.delegate = c
        tv.onExitTop = { [weak c] in c?.parent.onExitTop?() }
        tv.onArrow = { [weak c] delta in c?.handleArrow(delta) ?? false }
        tv.onWidthChange = { [weak c] in DispatchQueue.main.async { c?.widthChanged() } }
        tv.onPasteImage = { [weak c] data in c?.parent.onPasteImage(data) }
        tv.backgroundColor = .clear
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 96, right: 4)
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.accessibilityLabel = "Note text"
        // Our own drop handling: PDFs are added to the note, text is inserted where it's dropped.
        for interaction in tv.interactions where interaction is UIDropInteraction { tv.removeInteraction(interaction) }
        tv.addInteraction(UIDropInteraction(delegate: c))
        let tap = UITapGestureRecognizer(target: c, action: #selector(NoteTextCoordinator.handleTap(_:)))
        tap.delegate = c
        tv.addGestureRecognizer(tap)
        let doubleTap = UITapGestureRecognizer(target: c, action: #selector(NoteTextCoordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = c
        tv.addGestureRecognizer(doubleTap)
        tv.historyUndoManager = undoManager
        c.textView = tv
        c.update(from: self)
        return tv
    }

    func updateUIView(_ tv: NoteUITextView, context: Context) {
        tv.historyUndoManager = undoManager
        context.coordinator.update(from: self)
    }
}
#endif

@MainActor
final class NoteTextCoordinator: NSObject {
    var parent: NoteTextView
    #if os(macOS)
    weak var textView: NoteNSTextView?
    #else
    weak var textView: NoteUITextView?
    #endif
    /// The tag the caret is in (shown as plain text until it's finished).
    private var activeTag: NSRange?
    /// The link title the caret is in, if any (its brackets show while editing).
    private var activeLink: NSRange?
    private var markers = NoteStyler.Markers()
    /// The text `markers` was computed for (selection can change before the text change is handled).
    private var markersText = ""
    private var isApplying = false
    private var lastStyle: NoteTextStyle?
    private var lastFocusToken: Int
    private var isPDFTargeted = false
    /// Tags only count as "being typed" while you're editing the text.
    private var isFocused = false
    private var timer: Timer?
    private var lastAutocomplete: Autocomplete?
    private var lastRevealID: UUID?
    /// The passage being shown after a reveal (a tagged part): tinted very lightly until you tap elsewhere or type.
    private var revealRange: NSRange?
    private var revealedAt = Date.distantPast
    /// How strong the tagged part's tint is: a whisper of the accent.
    static let revealTint = 0.55
    /// Where the table the caret is in starts; that table shows as text to edit.
    private var tableUnderCaret: Int?
    /// Text column width the tables were fitted to.
    private var lastWidth: CGFloat = 0

    init(_ parent: NoteTextView) {
        self.parent = parent
        lastFocusToken = parent.focusToken
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(fileArrived(_:)), name: .cnFileArrived, object: nil)
    }

    /// A picture came down from iCloud: make room for it and draw it.
    @objc private func fileArrived(_ note: Notification) {
        guard let name = note.object as? String, string.contains(name) else { return }
        isApplying = true
        restyle()
        isApplying = false
    }

    // MARK: Platform access

    private var storage: NSTextStorage? { textView?.textStorage }
    private var layout: NoteLayoutManager? { textView?.noteLayout }

    private var string: String {
        #if os(macOS)
        textView?.string ?? ""
        #else
        textView?.text ?? ""
        #endif
    }

    private func setString(_ text: String) {
        #if os(macOS)
        textView?.string = text
        #else
        textView?.text = text
        #endif
    }

    private var selected: NSRange {
        get {
            #if os(macOS)
            textView?.selectedRange() ?? NSRange(location: 0, length: 0)
            #else
            textView?.selectedRange ?? NSRange(location: 0, length: 0)
            #endif
        }
        set {
            #if os(macOS)
            textView?.setSelectedRange(newValue)
            #else
            textView?.selectedRange = newValue
            #endif
        }
    }

    private var hasMarkedText: Bool {
        #if os(macOS)
        textView?.hasMarkedText() ?? false
        #else
        textView?.markedTextRange != nil
        #endif
    }

    private var reduceMotion: Bool {
        #if os(macOS)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        UIAccessibility.isReduceMotionEnabled
        #endif
    }

    private func clamp(_ r: NSRange) -> NSRange {
        let length = (string as NSString).length
        let location = r.location == NSNotFound ? length : min(max(0, r.location), length)
        return NSRange(location: location, length: min(max(0, r.length), length - location))
    }

    // MARK: SwiftUI → view

    func update(from view: NoteTextView) {
        parent = view
        guard textView != nil else { return }
        #if os(macOS)
        textView?.liveQuoteClicks = view.liveQuoteClicks
        textView?.onQuoteCard = view.onQuoteCard
        #endif
        isApplying = true
        defer { isApplying = false }
        if string != view.text {
            setString(view.text)
            selected = clamp(view.selection)
            activeTag = isFocused ? NoteMarkup.activeTag(in: view.text, selection: selected) : nil
            restyle()
        } else if selected != clamp(view.selection) {
            selected = clamp(view.selection)
            if refreshActiveTag() { restyle() }
        }
        if let layout, layout.selectedImage != view.selectedImage {
            layout.selectedImage = view.selectedImage
            #if os(macOS)
            textView?.needsDisplay = true
            #else
            textView?.setNeedsDisplay()
            for sub in textView?.subviews ?? [] { sub.setNeedsDisplay() }
            #endif
        }
        if view.style != lastStyle {
            lastStyle = view.style
            restyle()
        }
        if let reveal = view.reveal, reveal.id != lastRevealID {
            lastRevealID = reveal.id
            show(clamp(reveal.range))
        }
        if view.focusToken != lastFocusToken {
            lastFocusToken = view.focusToken
            DispatchQueue.main.async { [weak self] in
                guard let tv = self?.textView else { return }
                #if os(macOS)
                tv.window?.makeFirstResponder(tv)
                #else
                tv.becomeFirstResponder()
                #endif
            }
        }
    }

    /// Scroll so the passage starts near the top and tint it lightly, so you can see which part was tagged.
    private func show(_ range: NSRange) {
        guard range.length > 0 else { return }
        revealRange = range
        revealedAt = .now
        restyle()
        // After layout, so the passage's position is known.
        DispatchQueue.main.async { [weak self] in
            guard let tv = self?.textView else { return }
            #if os(macOS)
            tv.scrollRangeToVisible(range)
            #else
            tv.layoutIfNeeded()
            guard let start = tv.position(from: tv.beginningOfDocument, offset: range.location) else { return }
            let caret = tv.caretRect(for: start)
            let maxY = max(0, tv.contentSize.height + tv.adjustedContentInset.bottom - tv.bounds.height)
            let y = min(max(-tv.adjustedContentInset.top, caret.minY - 60), maxY)
            tv.setContentOffset(CGPoint(x: 0, y: y), animated: !(self?.reduceMotion ?? false))
            #endif
        }
    }

    private func restyle() {
        guard let storage, !hasMarkedText else { return }
        var styler = NoteStyler(style: parent.style, tagColor: parent.tagColor, quoteColor: parent.quoteColor)
        styler.availableWidth = textWidth
        lastWidth = textWidth
        tableUnderCaret = currentTable()
        markers = styler.apply(to: storage, activeTag: activeTag, activeLink: activeLink,
                               caret: isFocused ? selected.location : nil)
        markersText = storage.string
        if let r = revealRange, NSMaxRange(r) <= storage.length {
            #if os(macOS)
            storage.addAttribute(.backgroundColor, value: NSColor(CNColor.accentSubtle.opacity(Self.revealTint)), range: r)
            #else
            storage.addAttribute(.backgroundColor, value: UIColor(CNColor.accentSubtle.opacity(Self.revealTint)), range: r)
            #endif
        }
        textView?.typingAttributes = styler.baseAttributes
    }

    // MARK: View → SwiftUI

    fileprivate func handleTextChange() {
        guard !isApplying else { return }
        revealRange = nil
        reportSelection()
        refreshActiveTag()
        restyle()
        parent.onChange(string)
    }

    fileprivate func handleSelectionChange() {
        guard !isApplying else { return }
        if snapOutOfHiddenMarks() { return }
        if snapOutOfQuoteCards() { return }
        lastCaret = selected.location
        // Tapping outside the tagged part (not the reveal's own caret move) clears its tint.
        if let r = revealRange, Date.now.timeIntervalSince(revealedAt) > 0.8,
           NSIntersectionRange(selected, r).length == 0, !NSLocationInRange(selected.location, r) {
            revealRange = nil
            restyle()
        }
        if parent.selectedImage != nil { parent.onImage(nil) }
        reportSelection()
        let tableChanged = currentTable() != tableUnderCaret
        if refreshActiveTag() || tableChanged { restyle() }
    }

    /// Width of the text column (inside the line fragment padding).
    private var textWidth: CGFloat {
        guard let container = layout?.textContainers.first else { return 0 }
        #if os(macOS)
        let width = textView?.bounds.width ?? container.size.width
        #else
        let width = container.size.width
        #endif
        return max(0, width - container.lineFragmentPadding * 2)
    }

    /// The table the caret is in (where it starts), while editing.
    private func currentTable() -> Int? {
        guard isFocused, string.contains("|") else { return nil }
        return NoteTable.blocks(in: string).first { NoteTable.contains($0, selected.location) }?.lines.first?.location
    }

    /// The view got wider or narrower: fit the tables again.
    func widthChanged() {
        guard abs(textWidth - lastWidth) > 0.5, string.contains("|") || string.contains("![](") else { return }
        restyle()
    }

    func focusChanged(_ focused: Bool) {
        isFocused = focused
        parent.onFocusChange(focused)
        if focused, refreshActiveTag() { restyle() }
        // Leaving the text finishes the tag being typed.
        if !focused, let tag = activeTag {
            activeTag = nil
            animateBubble(at: tag.location)
            restyle()
        }
        if !focused { activeLink = nil }
        if currentTable() != tableUnderCaret { restyle() }
        reportAutocomplete()
    }

    func setPDFTargeted(_ targeted: Bool) {
        guard targeted != isPDFTargeted else { return }
        isPDFTargeted = targeted
        parent.onPDFTargeted(targeted)
    }

    private func reportSelection() {
        let s = selected
        if parent.selection != s { parent.selection = s }
    }

    /// Track the tag the caret is in. When the caret leaves a tag (Tab, Return, space, click away), it pops into a bubble.
    @discardableResult
    private func refreshActiveTag() -> Bool {
        let linkChanged = refreshActiveLink()
        let changed = refreshTag() || linkChanged
        reportAutocomplete()
        return changed
    }

    /// Tells the editor what's being typed (a tag or a link title) and where the caret is, after layout.
    private func reportAutocomplete() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let ns = self.string as NSString
            var value: Autocomplete?
            if let caret = self.caretRect() {
                if let link = self.activeLink, NSMaxRange(link) <= ns.length {
                    value = Autocomplete(kind: .link, query: ns.substring(with: link), caret: caret)
                } else if let tag = self.activeTag, NSMaxRange(tag) <= ns.length {
                    value = Autocomplete(kind: .tag, query: ns.substring(with: tag), caret: caret)
                }
            }
            if value != self.lastAutocomplete {
                self.lastAutocomplete = value
                self.parent.onAutocomplete(value)
            }
        }
    }

    /// The caret's rect in the visible part of the text view, top-left origin.
    private func caretRect() -> CGRect? {
        guard let tv = textView else { return nil }
        #if os(macOS)
        guard let window = tv.window, let scroll = tv.enclosingScrollView else { return nil }
        let screen = tv.firstRect(forCharacterRange: NSRange(location: selected.location, length: 0), actualRange: nil)
        guard screen != .zero else { return nil }
        let inWindow = window.convertFromScreen(screen)
        let r = scroll.convert(inWindow, from: nil)
        return CGRect(x: r.minX, y: scroll.bounds.height - r.maxY, width: max(1, r.width), height: r.height)
        #else
        guard let pos = tv.selectedTextRange?.end else { return nil }
        let r = tv.caretRect(for: pos)
        return r.offsetBy(dx: -tv.contentOffset.x, dy: -tv.contentOffset.y)
        #endif
    }

    /// Tracks the link title being typed (its brackets show while editing).
    private func refreshActiveLink() -> Bool {
        let link = isFocused ? NoteMarkup.activeLink(in: string, selection: selected) : nil
        guard link?.inner != activeLink else { return false }
        activeLink = link?.inner
        return true
    }

    private func refreshTag() -> Bool {
        let text = string
        let new = isFocused ? NoteMarkup.activeTag(in: text, selection: selected) : nil
        guard new != activeTag else { return false }
        if let old = activeTag,
           let finished = NoteMarkup.tagRanges(in: text).first(where: { $0.location == old.location }),
           finished != new {
            animateBubble(at: finished.location)
        }
        activeTag = new
        return true
    }

    private func animateBubble(at location: Int) {
        guard !reduceMotion, let layout else { return }
        layout.bubbleAnimations[location] = CACurrentMediaTime()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard let layout, let storage else {
            timer?.invalidate(); timer = nil
            return
        }
        let now = CACurrentMediaTime()
        layout.bubbleAnimations = layout.bubbleAnimations.filter { now - $0.value < NoteLayoutManager.bubbleDuration }
        layout.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: storage.length))
        if layout.bubbleAnimations.isEmpty {
            timer?.invalidate(); timer = nil
        }
    }

    /// The caret never sits inside a hidden mark (or before a heading's "# "), so typing can't break the formatting.
    /// Where the caret was last, to tell which way it's moving.
    private var lastCaret = 0

    /// The caret can't sit in a coded quote card (its text is read-only): arrow keys and clicks step over it.
    /// Moving up past a card that starts the notes goes on into the title.
    private func snapOutOfQuoteCards() -> Bool {
        let sel = selected
        guard sel.length == 0, !hasMarkedText,
              let out = LiveQuote.caretOutsideCards(sel.location, movingBack: sel.location < lastCaret, in: string) else { return false }
        lastCaret = out.location
        selected = NSRange(location: out.location, length: 0) // triggers another selection change, reported normally
        if out.atTop, let exit = parent.onExitTop { DispatchQueue.main.async { exit() } }
        return true
    }

    private func snapOutOfHiddenMarks() -> Bool {
        let sel = selected
        guard sel.length == 0, !hasMarkedText, markersText == string else { return false }
        let inside = markers.hidden.first { sel.location > $0.location && sel.location < NSMaxRange($0) }
            ?? markers.headingPrefixes.first { sel.location == $0.location }
        guard let mark = inside, NSMaxRange(mark) <= (string as NSString).length else { return false }
        selected = NSRange(location: NSMaxRange(mark), length: 0) // triggers another selection change, reported normally
        return true
    }

    /// Backspace at the start of a heading's text turns it back into normal text (removes the hidden "# ").
    fileprivate func handleBackspace() -> Bool {
        let sel = selected
        guard sel.length == 0, markersText == string,
              let prefix = markers.headingPrefixes.first(where: { NSMaxRange($0) == sel.location }) else { return false }
        replace(prefix, with: "", selection: NSRange(location: prefix.location, length: 0))
        return true
    }

    // MARK: Keys and taps

    /// Tab right after a tag finishes it: a space is typed so the caret moves out and the tag becomes a bubble.
    fileprivate func handleTab() -> Bool {
        let sel = selected
        // Tab completes the tag or link being typed with the first suggestion.
        if activeTag != nil || activeLink != nil, parent.onAutocompleteAccept() { return true }
        guard sel.length == 0, let tag = activeTag, sel.location == NSMaxRange(tag) else { return false }
        replace(NSRange(location: sel.location, length: 0), with: " ")
        return true
    }

    /// ↑ / ↓ move through the tag or link suggestions while one is being typed.
    fileprivate func handleArrow(_ delta: Int) -> Bool {
        guard activeTag != nil || activeLink != nil else { return false }
        return parent.onAutocompleteMove(delta)
    }

    fileprivate func handleReturn() -> Bool {
        let sel = selected
        // Return in a link being typed picks the highlighted suggested note.
        if activeLink != nil, parent.onAutocompleteAccept() { return true }
        // Return in a tag picks a suggestion chosen with the arrow keys.
        if activeTag != nil, parent.onAutocompleteReturn() { return true }
        // Return at the start of a heading adds a line above it instead of splitting off its "# ".
        if sel.length == 0, markersText == string,
           let prefix = markers.headingPrefixes.first(where: { NSMaxRange($0) == sel.location }) {
            replace(NSRange(location: prefix.location, length: 0), with: "\n",
                    selection: NSRange(location: sel.location + 1, length: 0))
            return true
        }
        guard sel.length == 0, let r = NoteMarkup.returnReplacement(in: string, at: sel.location) else { return false }
        replace(r.range, with: r.text)
        return true
    }

    func toggleCheckbox(at marker: Int) {
        guard let r = NoteMarkup.checkboxToggle(in: string, marker: marker) else { return }
        replace(r.range, with: r.text, selection: selected)
    }

    private func replace(_ range: NSRange, with text: String, selection: NSRange? = nil) {
        guard let storage else { return }
        #if os(macOS)
        guard let tv = textView, tv.shouldChangeText(in: range, replacementString: text) else { return }
        storage.replaceCharacters(in: range, with: text)
        selected = selection ?? NSRange(location: range.location + (text as NSString).length, length: 0)
        tv.didChangeText()
        #else
        guard LiveQuote.allowsEdit(range, with: text, in: storage.string) else { return }
        storage.replaceCharacters(in: range, with: text)
        selected = selection ?? NSRange(location: range.location + (text as NSString).length, length: 0)
        handleTextChange()
        #endif
    }
}

#if os(macOS)
extension NoteTextCoordinator: NSTextViewDelegate {
    func undoManager(for view: NSTextView) -> UndoManager? { parent.undoManager }
    func textDidChange(_ notification: Notification) { handleTextChange() }
    func textViewDidChangeSelection(_ notification: Notification) { handleSelectionChange() }

    /// Coded live quotes are read-only (formatting-only changes pass a nil string and are fine).
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text else { return true }
        return LiveQuote.allowsEdit(range, with: text, in: textView.string)
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertTab(_:)) { return handleTab() }
        if selector == #selector(NSResponder.insertNewline(_:)) { return handleReturn() }
        if selector == #selector(NSResponder.deleteBackward(_:)) {
            if let exit = parent.onExitTop, selected == NSRange(location: 0, length: 0) { exit(); return true }
            return handleBackspace()
        }
        if selector == #selector(NSResponder.moveUp(_:)), handleArrow(-1) { return true }
        if selector == #selector(NSResponder.moveDown(_:)), handleArrow(1) { return true }
        if selector == #selector(NSResponder.moveUp(_:)), let exit = parent.onExitTop, caretOnFirstLine(textView) {
            exit()
            return true
        }
        return false
    }

    /// Whether the caret is on the first line as shown (wrapped lines count separately).
    private func caretOnFirstLine(_ tv: NSTextView) -> Bool {
        guard selected.length == 0, let layout = tv.layoutManager else { return false }
        if selected.location == 0 || tv.string.isEmpty { return true }
        let glyph = layout.glyphIndexForCharacter(at: min(selected.location, max(0, (tv.string as NSString).length - 1)))
        let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let first = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        return line.minY <= first.minY && !(tv.string as NSString).substring(to: selected.location).contains("\n")
    }

    /// A short menu of keyboard commands — Cut, Copy, Paste, Select All, then formatting — instead of
    /// the long system menu (Spelling, Substitutions, Services, Font…).
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        let m = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String, symbol: String) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            m.addItem(item)
        }
        add("Cut", #selector(NSText.cut(_:)), "x", symbol: "scissors")
        add("Copy", #selector(NSText.copy(_:)), "c", symbol: "doc.on.doc")
        add("Paste", #selector(NSText.paste(_:)), "v", symbol: "doc.on.clipboard")
        add("Select All", #selector(NSText.selectAll(_:)), "a", symbol: "selection.pin.in.out")
        if !parent.formatMenu.isEmpty {
            m.addItem(.separator())
            for (i, entry) in parent.formatMenu.enumerated() {
                let item = NSMenuItem(title: entry.title, action: #selector(runFormatItem(_:)), keyEquivalent: "")
                item.target = self
                item.tag = i
                item.image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
                if let combo = entry.combo, case .char(let c) = combo.key {
                    item.keyEquivalent = c
                    var mask: NSEvent.ModifierFlags = []
                    if combo.command { mask.insert(.command) }
                    if combo.shift { mask.insert(.shift) }
                    if combo.option { mask.insert(.option) }
                    if combo.control { mask.insert(.control) }
                    item.keyEquivalentModifierMask = mask
                }
                m.addItem(item)
            }
        }
        return m
    }

    @objc func runFormatItem(_ sender: NSMenuItem) {
        guard parent.formatMenu.indices.contains(sender.tag) else { return }
        parent.onTool(parent.formatMenu[sender.tag].tool)
    }
}
#else
extension NoteTextCoordinator: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { handleTextChange() }
    func textViewDidChangeSelection(_ textView: UITextView) { handleSelectionChange() }
    func textViewDidBeginEditing(_ textView: UITextView) { focusChanged(true) }
    func textViewDidEndEditing(_ textView: UITextView) { focusChanged(false) }

    /// Edit menu (tap the selection, or right-click with a pointer): Cut / Copy / Paste and spelling fixes,
    /// then the formatting commands — not Look Up, Translate, Share and the rest.
    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                  suggestedActions: [UIMenuElement]) -> UIMenu? {
        let keep: Set<UIMenu.Identifier> = [.standardEdit, .replace]
        var children = suggestedActions.filter { element in
            guard let menu = element as? UIMenu else { return true }
            return keep.contains(menu.identifier)
        }
        if !parent.formatMenu.isEmpty {
            let format = parent.formatMenu.map { entry in
                UIAction(title: entry.title, image: UIImage(systemName: entry.symbol),
                         discoverabilityTitle: entry.combo?.display) { [weak self] _ in self?.parent.onTool(entry.tool) }
            }
            children.append(UIMenu(title: "Format", image: UIImage(systemName: "textformat"), children: format))
        }
        return UIMenu(children: children)
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard LiveQuote.allowsEdit(range, with: text, in: textView.text) else { return false }
        if range.length == 0, text == "\t" { return !handleTab() }
        if range.length == 0, text == "\n" { return !handleReturn() }
        if range.length == 1, text.isEmpty, NSMaxRange(range) == selected.location, selected.length == 0 { return !handleBackspace() }
        return true
    }
}

extension NoteTextCoordinator: UIGestureRecognizerDelegate {
    private func checkboxMarker(at point: CGPoint) -> Int? {
        guard let tv = textView else { return nil }
        let origin = CGPoint(x: tv.textContainerInset.left, y: tv.textContainerInset.top)
        return tv.noteLayout.checkboxHits().first {
            $0.rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -8, dy: -8).contains(point)
        }?.marker
    }

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: textView)
        if let quote = link(at: point, key: .cnLiveQuote) {
            if let onCard = parent.onQuoteCard, let click = card(at: point, link: quote) { onCard(click); return }
            if parent.liveQuoteClicks == 1 { parent.onLiveQuote(quote) }
            return
        }
        if let marker = checkboxMarker(at: point) { toggleCheckbox(at: marker) }
        else if let title = link(at: point) { parent.onOpenLink(title) }
        else if let name = image(at: point) { parent.onImage(name) }
    }

    @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if parent.liveQuoteClicks == 2, let quote = link(at: gesture.location(in: textView), key: .cnLiveQuote) {
            parent.onLiveQuote(quote)
        }
    }

    // Only taps on a checkbox, a link or a coded quote are ours; the text view's own taps wait for this one to fail.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let point = touch.location(in: textView)
        if (gestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2 {
            return link(at: point, key: .cnLiveQuote) != nil
        }
        return checkboxMarker(at: point) != nil || link(at: point) != nil || link(at: point, key: .cnLiveQuote) != nil
            || image(at: point) != nil
    }

    /// The quote card holding the words at `point`, and where it shows (relative to what's scrolled into view).
    private func card(at point: CGPoint, link: String) -> QuoteCardClick? {
        guard let tv = textView else { return nil }
        let p = CGPoint(x: point.x - tv.textContainerInset.left, y: point.y - tv.textContainerInset.top)
        var fraction: CGFloat = 0
        let index = tv.noteLayout.characterIndexForGlyph(at: tv.noteLayout.glyphIndex(for: p, in: tv.textContainer, fractionOfDistanceThroughGlyph: &fraction))
        guard let range = LiveQuote.lockedRanges(in: tv.text).first(where: { NSLocationInRange(index, $0) }) else { return nil }
        let glyphs = tv.noteLayout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let box = tv.noteLayout.boundingRect(forGlyphRange: glyphs, in: tv.textContainer)
            .offsetBy(dx: tv.textContainerInset.left - tv.contentOffset.x, dy: tv.textContainerInset.top - tv.contentOffset.y)
        return QuoteCardClick(range: range, link: link, rect: box)
    }

    private func image(at point: CGPoint) -> String? {
        guard let tv = textView else { return nil }
        let origin = CGPoint(x: tv.textContainerInset.left, y: tv.textContainerInset.top)
        return tv.noteLayout.imageHits().first { $0.rect.offsetBy(dx: origin.x, dy: origin.y).contains(point) }?.fileName
    }

    private func link(at point: CGPoint, key: NSAttributedString.Key = .cnNoteLink) -> String? {
        guard let tv = textView, let storage = tv.textStorage as NSTextStorage? else { return nil }
        let p = CGPoint(x: point.x - tv.textContainerInset.left, y: point.y - tv.textContainerInset.top)
        if key == .cnNoteLink, let title = tv.noteLayout.tableLink(at: p) { return title }
        let container = tv.textContainer
        var fraction: CGFloat = 0
        let glyph = tv.noteLayout.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: &fraction)
        guard tv.noteLayout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
            .insetBy(dx: -4, dy: -4).contains(p) else { return nil }
        let index = tv.noteLayout.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return nil }
        return storage.attribute(key, at: index, effectiveRange: nil) as? String
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other.view === textView
    }
}

extension NoteTextCoordinator: UIDropInteractionDelegate {
    private func hasPDF(_ session: UIDropSession) -> Bool {
        session.hasItemsConforming(toTypeIdentifiers: [UTType.pdf.identifier])
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        hasPDF(session) || session.canLoadObjects(ofClass: NSString.self)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        setPDFTargeted(hasPDF(session))
        return UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) { setPDFTargeted(false) }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) { setPDFTargeted(false) }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        setPDFTargeted(false)
        if hasPDF(session) {
            parent.onDropPDFProviders(session.items.map(\.itemProvider))
            return
        }
        guard let tv = textView else { return }
        let point = session.location(in: tv)
        let offset = tv.closestPosition(to: point).map { tv.offset(from: tv.beginningOfDocument, to: $0) }
            ?? (tv.text as NSString).length
        _ = session.loadObjects(ofClass: NSString.self) { [weak self] items in
            let text = items.compactMap { $0 as? String }.joined(separator: "\n")
            guard !text.isEmpty else { return }
            MainActor.assumeIsolated { self?.replace(NSRange(location: offset, length: 0), with: text) }
        }
    }
}
#endif
