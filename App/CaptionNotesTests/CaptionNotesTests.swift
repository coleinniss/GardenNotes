import Testing
import Foundation
import CoreGraphics
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import CaptionNotesUI
@testable import CaptionNotes

struct TagParserTests {
    @Test func findsTagsButNotHeadings() {
        let text = "# Heading\n## Sub\nSee #class/bio and #exam, also #exam again.\nEmail a#b is not a tag. #2024 neither."
        #expect(TagParser.tags(in: text) == ["#class/bio", "#exam"])
    }

    @Test func nestedTagsAreWithinTheirParent() {
        #expect(TagParser.tag("#class/bio", isWithin: "#class"))
        #expect(TagParser.tag("#Class", isWithin: "#class"))
        #expect(!TagParser.tag("#classic", isWithin: "#class"))
    }
}

struct NoteTests {
    @Test func snippetSkipsTagOnlyLinesAndMarkdown() {
        let note = Note(title: "T", body: "#thesis/ch2\n\n## Argument\nAccess is a practice.")
        #expect(note.snippet == "Argument")
        #expect(Note(body: "- [ ] **Buy** milk").snippet == "Buy milk")
    }

    @Test func emptyNoteDetection() {
        #expect(Note(title: "  ", body: "\n").isEmpty)
        #expect(!Note(title: "", body: "x").isEmpty)
    }
}

@MainActor
struct NoteStoreTests {
    private func store() -> NoteStore { NoteStore(fileURL: nil, seed: SampleData.notes()) }

    @Test func filtersMatchTheSidebarRules() {
        let s = store()
        #expect(s.notes(in: .untagged).allSatisfy { $0.tags.isEmpty })
        #expect(s.notes(in: .tag("#class")).count == s.notes(in: .tag("#class/bio")).count)
        #expect(s.notes(in: .pdfs).count == 1)
        #expect(s.allTags.contains("#class"))  // implied parent of #class/bio
        #expect(s.count(.all) == s.notes.count)
    }

    @Test func deleteAndUndoRestoresTheNote() throws {
        let s = store()
        let id = try #require(s.notes.first?.id)
        let removed = try #require(s.delete(id))
        #expect(s.note(id) == nil)
        s.restore(removed)
        #expect(s.note(id) == removed)
    }

    @Test func emptyNewNotesAreDiscarded() {
        let s = store()
        let id = s.create()
        s.discardIfEmpty(id)
        #expect(s.note(id) == nil)
        let kept = s.create()
        s.update(kept) { $0.title = "Kept" }
        s.discardIfEmpty(kept)
        #expect(s.note(kept) != nil)
    }

    @Test func addingATagFilesTheNote() throws {
        let s = store()
        let note = try #require(s.notes(in: .untagged).first)
        let tag = "#class"
        s.addTag(tag, to: note.id)
        #expect(s.note(note.id)?.tags == [tag])
    }

    @Test func nestedTagsInheritTheirParentsColor() {
        let s = store()
        s.setColor(.green, for: "#class")
        #expect(s.color(for: "#class/bio") == .green)
        #expect(s.ownColor(for: "#class/bio") == nil)
        s.setColor(.pink, for: "#Class/Bio")
        #expect(s.color(for: "#class/bio") == .pink)
        s.setColor(nil, for: "#class/bio")
        #expect(s.color(for: "#class/bio") == .green)
        let note = s.notes(in: .tag("#class/bio")).first!
        #expect(note.cellModel(color: s.color(for:)).tagColors["#class/bio"] != nil)
    }

    @Test func tagColorsSurviveSaveAndReload() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cn-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let s = NoteStore(fileURL: url, seed: SampleData.notes())
        s.setColor(.blue, for: "#thesis")
        s.saveNow()
        let reloaded = NoteStore(fileURL: url, seed: [])
        #expect(reloaded.color(for: "#thesis") == .blue)
        #expect(reloaded.notes.count == s.notes.count)
    }

    @Test func emptyLaunchStartsWithNoNotes() {
        #expect(NoteStore(fileURL: nil, seed: []).notes.isEmpty)
        #expect(TagParser.leafName("#class/bio") == "bio")
        #expect(TagParser.leafName("#exam") == "exam")
    }

    @Test func newNoteInATagViewIsPreTagged() {
        let s = store()
        let id = s.create(in: .tag("#thesis"))
        #expect(s.note(id)?.tags == ["#thesis"])
    }
}

struct TextEditingTests {
    @Test func boldWrapsAndUnwrapsTheSelection() {
        let e = TextEditing.wrap("make this bold", selection: 10..<14, marker: "**")
        #expect(e.text == "make this **bold**")
        #expect(e.selection == 12..<16)
        let back = TextEditing.wrap(e.text, selection: 10..<18, marker: "**")
        #expect(back.text == "make this bold")
    }

    @Test func boldWithNoSelectionPutsTheCursorInside() {
        let e = TextEditing.wrap("ab", selection: 1..<1, marker: "**")
        #expect(e.text == "a****b")
        #expect(e.selection == 3..<3)
    }

    @Test func headingTogglesAndReplacesOtherPrefixes() {
        let text = "one\ntwo\nthree"
        let h1 = TextEditing.setLinePrefix("# ", in: text, selection: 5..<5)
        #expect(h1.text == "one\n# two\nthree")
        #expect(TextEditing.headingLevel(in: h1.text, at: 6) == 1)
        let h2 = TextEditing.setLinePrefix("## ", in: h1.text, selection: 7..<7)
        #expect(h2.text == "one\n## two\nthree")
        let off = TextEditing.setLinePrefix("## ", in: h2.text, selection: 8..<8)
        #expect(off.text == text)
    }

    @Test func checklistPrefixAndToggle() {
        let e = TextEditing.setLinePrefix("- [ ] ", in: "milk", selection: 4..<4)
        #expect(e.text == "- [ ] milk")
        #expect(e.selection == 10..<10)
        #expect(TextEditing.toggleCheckbox(in: e.text, at: 3) == "- [x] milk")
        #expect(TextEditing.toggleCheckbox(in: "plain", at: 0) == nil)
    }

    @Test func worksWithEmojiOffsets() {
        let text = "👋🏽 hi"
        let n = text.utf16.count
        let e = TextEditing.insert(" #", in: text, selection: n..<n)
        #expect(e.text == "👋🏽 hi #")
        #expect(e.selection == (n + 2)..<(n + 2))
    }
}

struct AttachmentTests {
    /// Writes a one-page PDF to a temp file.
    private func makePDF(named name: String = "Ch7 respiration.pdf") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<3 { ctx.beginPDFPage(nil); ctx.endPDFPage() }
        ctx.closePDF()
        return url
    }

    @Test func importCopiesThePDFAndReadsPageCount() throws {
        let source = try makePDF()
        let a = try AttachmentStore.importPDF(from: source)
        defer { if let u = a.fileURL { try? FileManager.default.removeItem(at: u) } }
        #expect(a.title == "Ch7 respiration")
        #expect(a.pageCount == 3)
        #expect(FileManager.default.fileExists(atPath: a.fileURL!.path))
    }

    @Test func nonPDFsAreRejected() throws {
        let txt = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).txt")
        try "hi".write(to: txt, atomically: true, encoding: .utf8)
        #expect(throws: AttachmentError.self) { try AttachmentStore.importPDF(from: txt) }
    }

    @MainActor @Test func attachingAndUndoingRemoval() throws {
        let s = NoteStore(fileURL: nil, seed: [])
        let id = s.create()
        let a = Attachment(title: "Paper", fileName: "x.pdf", pageCount: 4)
        s.attach([a], to: id)
        #expect(s.notes(in: .pdfs).map(\.id) == [id])
        #expect(!(s.note(id)?.isEmpty ?? true))   // a note with only a PDF is kept
        let (removed, index) = try #require(s.removeAttachment(a.id, from: id))
        #expect(s.note(id)?.attachments.isEmpty == true)
        s.restoreAttachment(removed, at: index, in: id)
        #expect(s.note(id)?.attachments == [a])
    }

    @Test func oldLibrariesWithoutAttachmentsStillDecode() throws {
        let json = #"[{"id":"\#(UUID())","title":"Old","body":"b","kind":{"note":{}},"created":0,"modified":0}]"#
        let notes = try JSONDecoder().decode([Note].self, from: Data(json.utf8))
        #expect(notes.first?.attachments == [])
    }
}

struct NoteMarkupTests {
    @Test func tagRangesAndTheTagBeingTyped() {
        let text = "Read #class/bio and #exam/ now. Not a#tag or # heading"
        let ns = text as NSString
        #expect(NoteMarkup.tagRanges(in: text).map { ns.substring(with: $0) } == ["#class/bio", "#exam"])
        let end = ns.range(of: "#exam").upperBound
        #expect(NoteMarkup.activeTag(in: text, selection: NSRange(location: end, length: 0)).map(ns.substring) == "#exam")
        #expect(NoteMarkup.activeTag(in: text, selection: NSRange(location: end + 2, length: 0)) == nil)
    }

    @Test func checkboxesToggle() throws {
        let text = "Plan\n- [ ] Flashcards\n- [x] Practice exam"
        let boxes = NoteMarkup.checkboxes(in: text)
        #expect(boxes.map(\.checked) == [false, true])
        let r = try #require(NoteMarkup.checkboxToggle(in: text, marker: boxes[0].marker.location))
        let toggled = (text as NSString).replacingCharacters(in: r.range, with: r.text)
        #expect(toggled == "Plan\n- [x] Flashcards\n- [x] Practice exam")
        #expect(NoteMarkup.checkboxToggle(in: text, marker: 0) == nil)
    }

    @Test func returnContinuesAndEndsLists() {
        let item = "- [x] Done"
        #expect(NoteMarkup.returnReplacement(in: item, at: 10) == TextReplacement(range: NSRange(location: 10, length: 0), text: "\n- [ ] "))
        #expect(NoteMarkup.returnReplacement(in: "a\n- [ ] ", at: 8) == TextReplacement(range: NSRange(location: 2, length: 6), text: ""))
        #expect(NoteMarkup.returnReplacement(in: "- milk", at: 6)?.text == "\n- ")
        #expect(NoteMarkup.returnReplacement(in: "plain", at: 5) == nil)
    }
}

extension NSRange {
    fileprivate var upperBound: Int { NSMaxRange(self) }
}

@MainActor
struct NoteStylerTests {
    private func styled(_ text: String) -> (NSTextStorage, NoteStyler.Markers) {
        let storage = NSTextStorage(string: text)
        let styler = NoteStyler(style: NoteTextStyle(fontSize: 17, lineHeight: 1.5, tagColors: [:]), tagColor: { _ in nil })
        return (storage, styler.apply(to: storage, activeTag: nil))
    }

    @Test func headingMarksAreHiddenAndTheTextIsAHeading() throws {
        let (storage, markers) = styled("Intro\n# Big idea\n## Smaller")
        #expect(markers.headingPrefixes == [NSRange(location: 6, length: 2), NSRange(location: 17, length: 3)])
        let hashColor = storage.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? PlatformColor
        #expect(hashColor == PlatformColor.clear)
        let kern = try #require(storage.attribute(.kern, at: 6, effectiveRange: nil) as? CGFloat)
        #expect(kern < 0) // takes no space
        let font = try #require(storage.attribute(.font, at: 8, effectiveRange: nil) as? PlatformFont)
        #expect(font.pointSize > 17 * 1.4)
        let body = try #require(storage.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)
        #expect(body.pointSize == 17)
    }

    @Test func boldAndItalicMarksAreHidden() {
        let (storage, markers) = styled("a **b** _c_")
        #expect(markers.hidden.contains(NSRange(location: 2, length: 2)))
        #expect(markers.hidden.contains(NSRange(location: 8, length: 1)))
        #expect(storage.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? PlatformColor == PlatformColor.clear)
    }
}

@MainActor
struct ShortcutTests {
    @Test func defaultsAreUniqueAndAllowed() {
        let store = ShortcutStore(defaults: nil)
        let combos = ShortcutAction.allCases.compactMap(\.defaultCombo)
        #expect(Set(combos).count == combos.count)
        for action in ShortcutAction.allCases {
            if let combo = action.defaultCombo { #expect(store.problem(with: combo, for: action) == nil, "\(action)") }
        }
    }

    @Test func aShortcutInUseIsRefused() {
        let store = ShortcutStore(defaults: nil)
        #expect(store.set(.cmd("b"), for: .italic) == .inUse(by: .bold))
        #expect(store.combo(for: .italic) == .cmd("i"))           // unchanged
        #expect(store.set(.cmd("c"), for: .italic) == .reserved("Copy"))
        #expect(store.set(KeyCombo(.char("j")), for: .italic) == .needsModifier)
        #expect(store.set(.cmd("j"), for: .italic) == nil)
        #expect(store.combo(for: .italic) == .cmd("j"))
        // ⌘I is free now, so Bold can take it; resetting Italic back to ⌘I is then refused.
        #expect(store.set(.cmd("i"), for: .bold) == nil)
        #expect(store.reset(.italic) == .inUse(by: .bold))
    }

    @Test func clearedAndChangedShortcutsAreSaved() throws {
        let defaults = try #require(UserDefaults(suiteName: "cn-shortcuts-\(UUID())"))
        let store = ShortcutStore(defaults: defaults)
        store.set(.cmd("j", shift: true), for: .link)
        store.clear(.table)
        let reloaded = ShortcutStore(defaults: defaults)
        #expect(reloaded.combo(for: .link) == .cmd("j", shift: true))
        #expect(reloaded.combo(for: .table) == nil)
        #expect(reloaded.combo(for: .bold) == .cmd("b"))
        reloaded.resetAll()
        #expect(ShortcutStore(defaults: defaults).combo(for: .table) == .cmd("t", option: true))
    }

    @Test func displayAndRecordingSwitchesShortcutsOff() {
        let store = ShortcutStore(defaults: nil)
        #expect(KeyCombo.cmd("1", option: true).display == "⌥⌘1")
        #expect(KeyCombo(.delete, command: true, shift: true).display == "⇧⌘⌫")
        #expect(store.shortcut(for: .bold) != nil)
        store.isRecording = true
        #expect(store.shortcut(for: .bold) == nil)
    }
}

struct ReaderAnnotationTests {
    private let attachment = Attachment(title: "Reyes et al. 2024", fileName: "r.pdf", pageCount: 34)

    @Test func librariesSavedBeforeAnnotationsStillLoad() throws {
        let old = #"{"id":"\#(UUID().uuidString)","title":"Paper","fileName":"p.pdf","pageCount":3,"display":"link","added":0}"#
        let a = try JSONDecoder().decode(Attachment.self, from: Data(old.utf8))
        #expect(a.annotations.isEmpty)
        #expect(a.display == .link)
    }

    @Test func annotationsRoundTrip() throws {
        var a = ReaderAnnotation(kind: .ink, color: .peach, page: 11, rects: [CGRect(x: 1, y: 2, width: 3, height: 4)],
                                 quote: "q", comment: "c", tags: ["#exam"])
        a.strokes = [[PagePoint(CGPoint(x: 1, y: 1)), PagePoint(CGPoint(x: 5, y: 5))]]
        a.inkColor = .blue
        var att = attachment
        att.annotations = [a]
        let back = try JSONDecoder().decode(Attachment.self, from: JSONEncoder().encode(att))
        #expect(back.annotations == [a])
        #expect(back.annotations[0].bounds == CGRect(x: 1, y: 2, width: 3, height: 4))
    }

    @Test func quoteForTheNoteHasACitation() {
        let a = ReaderAnnotation(kind: .highlight, color: .peach, page: 11, quote: "Electrons pass\nalong", comment: "Same idea at 14:11.")
        #expect(a.quoteMarkdown(in: attachment) == "> “Electrons pass along”\n> — Reyes et al. 2024, p. 12\nSame idea at 14:11.")
        let note = ReaderAnnotation(kind: .note, page: 0, comment: "Check the review")
        #expect(note.quoteMarkdown(in: attachment) == "> “Check the review”\n> — Reyes et al. 2024, p. 1")
    }

    @Test func filterCombinesTextColorAndTags() {
        let a = ReaderAnnotation(kind: .highlight, color: .peach, page: 0, quote: "Proton gradient", tags: ["#exam", "#class/bio"])
        let b = ReaderAnnotation(kind: .highlight, color: .yellow, page: 0, quote: "Plant cells", tags: ["#question"])
        var f = AnnotationFilter()
        #expect(!f.isActive && f.matches(a) && f.matches(b))
        f.query = "proton"
        #expect(f.matches(a) && !f.matches(b))
        f.colors = [.yellow]
        #expect(!f.matches(a))
        f = AnnotationFilter(query: "", colors: [.peach], tags: ["#EXAM"])
        #expect(f.matches(a) && !f.matches(b))
        #expect(AnnotationFilter(query: " proton ", colors: [.peach], tags: ["#exam"]).summary == "Peach  #exam  “proton”")
    }

    @Test func readingOrderIsPageThenTopToBottom() {
        let low = ReaderAnnotation(kind: .highlight, page: 1, rects: [CGRect(x: 0, y: 100, width: 10, height: 10)])
        let high = ReaderAnnotation(kind: .highlight, page: 1, rects: [CGRect(x: 0, y: 600, width: 10, height: 10)])
        let first = ReaderAnnotation(kind: .note, page: 0, rects: [CGRect(x: 0, y: 0, width: 10, height: 10)])
        #expect([low, high, first].sorted(by: ReaderAnnotation.readingOrder).map(\.id) == [first.id, high.id, low.id])
    }

    @MainActor @Test func quotesAreFoundAcrossLineBreaks() {
        let text = "Electrons pass along a chain, pumping protons across\nthe membrane."
        let r = ReaderModel.range(of: "pumping protons across the membrane", in: text)
        #expect(r.location != NSNotFound)
        #expect((text as NSString).substring(with: r) == "pumping protons across\nthe membrane")
        #expect(ReaderModel.range(of: "not (there)", in: text).location == NSNotFound)
    }

    @Test func toolKeys() {
        #expect(ReaderTool.allCases.map(\.key) == ["v", "h", "u", "n", "t", "a", "i", "e"])
        #expect(ReaderTool.forKey("H") == .highlight)
        #expect(ReaderTool.forKey("x") == nil)
    }

    @MainActor @Test func annotationsUpdateTheNotesHighlightCount() {
        let store = NoteStore(fileURL: nil, seed: [])
        let id = store.createNote(with: attachment)
        store.updateAnnotations(attachment.id, in: id) { $0.append(ReaderAnnotation(kind: .highlight, page: 0, quote: "x")) }
        #expect(store.annotations(attachment.id, in: id).count == 1)
        #expect(store.note(id)?.kind == .pdf(highlights: 1))
        store.appendToNote("> “x”", noteID: id)
        store.appendToNote("> “y”", noteID: id)
        #expect(store.note(id)?.body == "> “x”\n\n> “y”\n")
    }

    @MainActor @Test func readerShortcutsDontCollide() {
        let store = ShortcutStore(defaults: nil)
        for a in ShortcutAction.Section.reader.actions {
            #expect(a.needsPDF)
            #expect(store.problem(with: a.defaultCombo!, for: a) == nil)
        }
    }
}

struct QuoteCardTests {
    @Test func quoteLinesFormOneCardEach() {
        let text = "Intro\n> “Electrons pass”\n> — TOCHI1502, p. 3\nMy comment\n\n> “Second”\n> — TOCHI1502, p. 4"
        let blocks = NoteMarkup.quoteBlocks(in: text)
        #expect(blocks.count == 2)
        #expect(blocks[0].lines.count == 2 && blocks[1].lines.count == 2)
        let ns = text as NSString
        #expect(NoteMarkup.isCitation(ns.substring(with: blocks[0].lines[1])))
        #expect(NoteMarkup.quoteText(ns.substring(with: blocks[0].lines[0])) == "Electrons pass")
    }

    @Test func cardColorComesFromTheAnnotation() {
        var att = Attachment(title: "TOCHI1502", fileName: "t.pdf", pageCount: 9)
        att.annotations = [ReaderAnnotation(kind: .highlight, color: .peach, page: 2, quote: "Electrons pass\nalong"),
                           ReaderAnnotation(kind: .note, color: .purple, page: 0, comment: "Check the review")]
        var note = Note()
        note.attachments = [att]
        #expect(note.highlightColor(forQuote: "Electrons pass along") == .peach)
        #expect(note.highlightColor(forQuote: "Check the review") == .purple)
        #expect(note.highlightColor(forQuote: "Something else") == nil)
    }

    @MainActor @Test func quoteMarksAreHiddenAndTheBlockIsACard() {
        let styler = NoteStyler(style: NoteTextStyle(fontSize: 17, lineHeight: 1.5, tagColors: [:]), tagColor: { _ in nil },
                                quoteColor: { _ in .peach })
        let storage = NSTextStorage(string: "> “Quote”\n> — TOCHI1502, p. 3\nAfter")
        let markers = styler.apply(to: storage, activeTag: nil)
        #expect(markers.hidden.contains(NSRange(location: 0, length: 2)))
        #expect(markers.hidden.contains(NSRange(location: 10, length: 4)))
        #expect(storage.attribute(.cnQuoteCard, at: 3, effectiveRange: nil) != nil)
        #expect(storage.attribute(.cnTagBubble, at: 15, effectiveRange: nil) != nil)
        #expect(storage.attribute(.cnQuoteCard, at: storage.length - 2, effectiveRange: nil) == nil)
    }
}

@MainActor struct SharingTests {
    @Test func sharingANoteMakesASpaceAndStoppingRemovesIt() {
        let store = NoteStore(fileURL: nil, seed: [Note(title: "Plan", body: "x")])
        let id = store.notes[0].id
        let r = store.share(id, with: SpaceSharing.parse("Jensen, dr. kim; Jensen"), as: .viewOnly)
        #expect(r?.space == "Plan")
        #expect(r?.added.map(\.name) == ["Jensen", "dr. kim"])
        #expect(store.note(id)?.space == "Plan")
        let sharing = store.sharing(for: store.note(id)!)
        #expect(sharing?.people.count == 3)
        #expect(sharing?.people.first?.role == .owner)
        #expect(sharing?.others.allSatisfy { $0.role == .invited && $0.invitedAs == .viewOnly } == true)
        // Inviting someone already there adds no one.
        #expect(store.invite(["jensen"], to: "Plan").isEmpty)
        store.stopSharing("Plan")
        #expect(store.spaceSharing["Plan"] == nil)
        #expect(store.note(id)?.space == nil)
    }

    @Test func existingSpaceKeepsItsNotesAfterStopping() {
        var n = Note(title: "Agenda"); n.space = "Study group"
        let store = NoteStore(fileURL: nil, seed: [n])
        store.share(n.id, with: ["Jensen"], as: .canEdit)
        let jensen = store.spaceSharing["Study group"]!.others[0]
        store.setRole(.viewOnly, for: jensen.id, in: "Study group")
        #expect(store.spaceSharing["Study group"]?.others[0].invitedAs == .viewOnly)
        store.setRole(nil, for: jensen.id, in: "Study group")
        #expect(store.spaceSharing["Study group"]?.others.isEmpty == true)
        store.stopSharing("Study group")
        #expect(store.note(n.id)?.space == "Study group")
    }

    @Test func namesReadNaturally() {
        let p = ["Jensen", "Dr. Kim", "alex@example.com"].map { SharedPerson(name: $0, role: .invited) }
        #expect(SpaceSharing.names(Array(p.prefix(1))) == "Jensen")
        #expect(SpaceSharing.names(Array(p.prefix(2))) == "Jensen and Dr. Kim")
        #expect(SpaceSharing.names(p) == "Jensen, Dr. Kim and alex@example.com")
    }

    @Test func exportIsMarkdownWithTitle() {
        let n = Note(title: "Plan", body: "Read 7.2")
        #expect(NoteExport.markdown(n) == "# Plan\n\nRead 7.2\n")
    }
}

@MainActor struct TrashTests {
    @Test func trashedNotesOnlyShowInTrash() {
        let a = Note(title: "A", body: "#exam"), b = Note(title: "B", body: "x")
        let store = NoteStore(fileURL: nil, seed: [a, b])
        store.moveToTrash(a.id)
        #expect(store.notes(in: .all).map(\.id) == [b.id])
        #expect(store.notes(in: .trash).map(\.id) == [a.id])
        #expect(store.count(.tag("#exam")) == 0)
        #expect(!store.allTags.contains("#exam"))
        store.putBack(a.id)
        #expect(store.count(.trash) == 0 && store.count(.all) == 2)
    }

    @Test func routerDeleteTrashesThenDeletes() {
        let a = Note(title: "A", body: "x")
        let store = NoteStore(fileURL: nil, seed: [a])
        let router = Router()
        router.delete(a.id, in: store)
        #expect(store.note(a.id)?.trashed != nil)
        router.delete(a.id, in: store)
        #expect(store.note(a.id) == nil)
    }

    @Test func emptyAndPurge() {
        var old = Note(title: "Old", body: "x"); old.trashed = Calendar.current.date(byAdding: .day, value: -31, to: .now)
        var recent = Note(title: "Recent", body: "x"); recent.trashed = .now
        let keep = Note(title: "Keep", body: "x")
        let store = NoteStore(fileURL: nil, seed: [old, recent, keep])
        store.purgeOldTrash()
        #expect(store.note(old.id) == nil && store.note(recent.id) != nil)
        #expect(store.emptyTrash().map(\.id) == [recent.id])
        #expect(store.notes.map(\.id) == [keep.id])
    }
}

@MainActor struct MoveNoteTests {
    @Test func droppingOnSidebarRowsMovesTheNote() {
        let a = Note(title: "A", body: "text")
        let store = NoteStore(fileURL: nil, seed: [a])
        let router = Router()
        #expect(router.move(a.id, to: .tag("#exam"), in: store))
        #expect(store.note(a.id)?.tags == ["#exam"])
        #expect(!router.move(a.id, to: .tag("#exam"), in: store)) // already tagged
        #expect(router.move(a.id, to: .space("Study group"), in: store))
        #expect(store.note(a.id)?.space == "Study group")
        #expect(router.move(a.id, to: .all, in: store))
        #expect(store.note(a.id)?.space == nil)
        #expect(router.move(a.id, to: .trash, in: store))
        #expect(store.note(a.id)?.trashed != nil)
        #expect(router.move(a.id, to: .all, in: store))
        #expect(store.note(a.id)?.trashed == nil)
        #expect(!router.move(a.id, to: .todos, in: store))
        #expect(!router.canMove(to: .today) && router.canMove(to: .trash))
    }
}

@MainActor struct LiveSessionTests {
    @Test func startingASessionMakesALiveSessionNote() {
        let store = NoteStore(fileURL: nil, seed: [])
        let router = Router()
        let id = router.startLiveSession(named: "Bio 101 · Lecture 10", tags: "#class/bio", in: store)
        #expect(router.liveSessionID == id)
        let note = store.note(id)
        #expect(note?.title == "Bio 101 · Lecture 10")
        #expect(note?.tags == ["#class/bio"])
        #expect(store.count(.liveSessions) == 1)
    }

    @Test func transcriptIsSavedAndSearchable() throws {
        var n = Note(title: "Lecture")
        n.transcript = [CaptionLine(start: 842, text: "The mitochondria make energy.")]
        #expect(n.transcript[0].stamp == "14:02")
        #expect(CaptionLine.stamp(3725) == "1:02:05")
        #expect(n.matches("mitochondria"))
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(n))
        #expect(decoded.transcript == n.transcript)
    }
}

struct NoteLinkTests {
    @Test func findsClosedLinkAtCaret() {
        let text = "See [[Lecture 9]] later"
        let link = NoteMarkup.activeLink(in: text, selection: NSRange(location: 10, length: 0))
        #expect(link?.closed == true)
        #expect(link.map { (text as NSString).substring(with: $0.inner) } == "Lecture 9")
    }

    @Test func findsLinkBeingTypedWithoutBrackets() {
        let text = "See [[Lec"
        let link = NoteMarkup.activeLink(in: text, selection: NSRange(location: 9, length: 0))
        #expect(link?.closed == false)
        #expect(link.map { (text as NSString).substring(with: $0.inner) } == "Lec")
    }

    @Test func emptyLinkFromShortcutIsActive() {
        let link = NoteMarkup.activeLink(in: "a [[]] b", selection: NSRange(location: 4, length: 0))
        #expect(link?.inner == NSRange(location: 4, length: 0))
    }

    @Test func noLinkOutsideBrackets() {
        #expect(NoteMarkup.activeLink(in: "See [[A]] then", selection: NSRange(location: 13, length: 0)) == nil)
        #expect(NoteMarkup.activeLink(in: "[[A\nb", selection: NSRange(location: 5, length: 0)) == nil)
    }
}


@MainActor
struct WidgetSyncTests {
    private func store(_ bodies: [String]) -> NoteStore {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        return NoteStore(fileURL: nil, seed: bodies.enumerated().map { i, body in
            Note(title: "N\(i)", body: body, created: base, modified: base.addingTimeInterval(Double(i)))
        })
    }

    @Test func openTodosComeFirstNewestNoteFirst() {
        let s = store(["- [ ] old\n- [x] done", "- [ ] **new** one"])
        let snap = WidgetSync.snapshot(of: s.notes)
        #expect(snap.openCount == 2)
        #expect(snap.todos.map(\.label) == ["new one", "old", "done"])
        #expect(snap.todos.first?.text == "**new** one")
    }

    @Test func checkingInWidgetChecksTheRightLine() throws {
        let s = store(["- [ ] same\n- [ ] same\n- [ ] other"])
        let second = try #require(WidgetSync.snapshot(of: s.notes).todos.first { $0.text == "same" && $0.occurrence == 1 })
        WidgetSync.setChecked(second, true, in: s)
        #expect(s.notes[0].body == "- [ ] same\n- [x] same\n- [ ] other")
        WidgetSync.setChecked(second, false, in: s)
        #expect(s.notes[0].body == "- [ ] same\n- [ ] same\n- [ ] other")
    }

    @Test func plainTextDropsMarks() {
        #expect(WidgetSync.plain("**Privacy:** see [[Ch. 2]] and _this_") == "Privacy: see Ch. 2 and this")
        #expect(WidgetSync.plain("snake_case_name") == "snake_case_name")
    }

    @Test func trashedNotesAreLeftOut() {
        let s = store(["- [ ] gone"])
        s.moveToTrash(s.notes[0].id)
        #expect(WidgetSync.snapshot(of: s.notes).todos.isEmpty)
    }
}

struct ShortcutDefaultsTests {
    @Test func everyDefaultShortcutIsUsedOnce() {
        let combos = ShortcutAction.allCases.compactMap { a in a.defaultCombo.map { ($0.display, a) } }
        let grouped = Dictionary(grouping: combos, by: \.0).filter { $0.value.count > 1 }
        #expect(grouped.isEmpty, "Shared defaults: \(grouped.mapValues { $0.map(\.1.title) })")
    }
}

struct ZoteroTests {
    private func item(_ json: String) throws -> ZoteroItem {
        try JSONDecoder().decode(ZoteroItem.self, from: Data(json.utf8))
    }

    @Test func highlightBecomesAReaderAnnotation() throws {
        let z = try item(#"""
        {"key":"ABCD1234","data":{"key":"ABCD1234","itemType":"annotation","parentItem":"PDF00001","annotationType":"highlight",
         "annotationText":"Captions help everyone","annotationComment":"Key claim","annotationColor":"#5fb236",
         "annotationPosition":"{\"pageIndex\":2,\"rects\":[[72,500,300,512],[72,486,200,498]]}",
         "tags":[{"tag":"Leaf studies"}],"dateAdded":"2025-03-01T10:00:00Z"}}
        """#)
        let a = try #require(ZoteroConvert.annotation(z))
        #expect(a.kind == .highlight && a.color == .green && a.page == 2)
        #expect(a.rects.count == 2 && a.rects[0].cg == CGRect(x: 72, y: 500, width: 228, height: 12))
        #expect(a.quote == "Captions help everyone" && a.comment == "Key claim")
        #expect(a.tags == ["#leaf-studies"] && a.zoteroKey == "ABCD1234")
    }

    @Test func colorsMapToTheSixHighlightColors() {
        #expect(ZoteroConvert.color("#ffd400") == .yellow)
        #expect(ZoteroConvert.color("#2ea8e5") == .blue)
        #expect(ZoteroConvert.color("#a28ae5") == .purple)
        #expect(ZoteroConvert.color("#ff6666") == .pink)
        #expect(ZoteroConvert.color(nil) == .yellow)
    }

    @Test func syncUpdatesZoteroAnnotationsAndKeepsOwnOnes() {
        var mine = ReaderAnnotation(kind: .note, page: 0, comment: "made here")
        mine.zoteroKey = nil
        var old = ReaderAnnotation(kind: .highlight, page: 1, quote: "old text"); old.zoteroKey = "K1"
        var gone = ReaderAnnotation(kind: .highlight, page: 2, quote: "deleted in Zotero"); gone.zoteroKey = "K2"
        var updated = ReaderAnnotation(kind: .highlight, page: 1, quote: "new text"); updated.zoteroKey = "K1"
        var new = ReaderAnnotation(kind: .underline, page: 3, quote: "brand new"); new.zoteroKey = "K3"

        let merged = ZoteroConvert.merge([mine, old, gone], with: [updated, new])
        #expect(merged.added == 1 && merged.removed == 1)
        #expect(merged.result.map(\.displayText) == ["made here", "new text", "brand new"])
        #expect(merged.result[1].id == old.id) // same annotation, so links and selection survive
    }

    @Test func citationUsesZoteroWhenThere() {
        var attachment = Attachment(id: UUID(), title: "Captioning in lectures", fileName: "x.pdf", pageCount: 10)
        let a = ReaderAnnotation(kind: .highlight, page: 4, quote: "q")
        #expect(a.citation(in: attachment) == "Captioning in lectures, p. 5")
        attachment.zotero = ZoteroSource(itemKey: "I", attachmentKey: "A", citation: "Hall et al., 2019", reference: "", lastSynced: .now)
        #expect(a.citation(in: attachment) == "Hall et al., 2019, p. 5")
        #expect(ZoteroConvert.plainCitation("<span>(Hall &amp; Kim, 2019)</span>") == "Hall & Kim, 2019")
    }
}

struct RemindersPlanTests {
    let note = UUID()
    func todo(_ text: String, _ ordinal: Int, checked: Bool = false) -> SyncTodo {
        SyncTodo(noteID: note, ordinal: ordinal, text: text, checked: checked, noteTitle: "Advisor meeting")
    }
    func link(_ id: String?, _ text: String, _ ordinal: Int, checked: Bool = false) -> ReminderLink {
        ReminderLink(reminderID: id, noteID: note, text: text, ordinal: ordinal, checked: checked, title: WidgetSync.plain(text))
    }

    @Test func newTodosBecomeReminders() {
        let plan = RemindersPlan.make(todos: [todo("Email Dr. Kim", 0)], reminders: [], links: [])
        #expect(plan.actions == [.create(todo("Email Dr. Kim", 0))])
    }

    @Test func checkingOffInRemindersChecksTheNote() {
        let t = todo("Email Dr. Kim", 0)
        let plan = RemindersPlan.make(todos: [t], reminders: [SyncReminder(id: "R1", title: "Email Dr. Kim", completed: true)],
                                      links: [link("R1", "Email Dr. Kim", 0)])
        #expect(plan.actions == [.setChecked(t, true)])
        #expect(plan.links.first?.checked == true)
    }

    @Test func checkingOffInTheNoteCompletesTheReminder() {
        let t = todo("Email Dr. Kim", 0, checked: true)
        let plan = RemindersPlan.make(todos: [t], reminders: [SyncReminder(id: "R1", title: "Email Dr. Kim", completed: false)],
                                      links: [link("R1", "Email Dr. Kim", 0)])
        #expect(plan.actions == [.update(reminderID: "R1", title: nil, completed: true, todo: t)])
    }

    @Test func editingTheLineRenamesTheReminder() {
        let t = todo("Email Dr. Kim re: ch. 2", 0)
        let plan = RemindersPlan.make(todos: [t], reminders: [SyncReminder(id: "R1", title: "Email Dr. Kim", completed: false)],
                                      links: [link("R1", "Email Dr. Kim", 0)])
        #expect(plan.actions == [.update(reminderID: "R1", title: "Email Dr. Kim re: ch. 2", completed: nil, todo: t)])
    }

    @Test func renamingInRemindersRenamesTheLine() {
        let t = todo("Email Dr. Kim", 0)
        let plan = RemindersPlan.make(todos: [t], reminders: [SyncReminder(id: "R1", title: "Call Dr. Kim", completed: false)],
                                      links: [link("R1", "Email Dr. Kim", 0)])
        #expect(plan.actions == [.rename(t, to: "Call Dr. Kim")])
    }

    @Test func removedLinesDeleteTheirReminder_deletedRemindersLeaveTheLine() {
        let keep = todo("Read ch. 3", 0)
        let plan = RemindersPlan.make(todos: [keep], reminders: [SyncReminder(id: "R2", title: "Old", completed: false)],
                                      links: [link("R1", "Read ch. 3", 0), link("R2", "Old", 1)])
        // R1 was deleted in Reminders: no action, and the line stays unsynced (not re-created).
        #expect(plan.actions == [.delete(reminderID: "R2")])
        #expect(plan.links == [link(nil, "Read ch. 3", 0)])
        let again = RemindersPlan.make(todos: [keep], reminders: [], links: plan.links)
        #expect(again.actions.isEmpty)
    }

    @Test func remindersAddedInTheRemindersAppAreAdopted() {
        let r = SyncReminder(id: "R9", title: "Buy printer paper", completed: false)
        let plan = RemindersPlan.make(todos: [], reminders: [r], links: [])
        #expect(plan.actions == [.adopt(r)])
    }
}

struct CaptionMarkTests {
    let line = CaptionLine(start: 842, text: "The mitochondria make most of the cell’s usable energy.")

    @Test func wordHighlightQuotesOnlyThoseWords() {
        var note = Note()
        note.title = "Lecture 9"
        note.transcript = [line]
        let mark = CaptionMark(kind: .highlight, lineID: line.id, time: line.start,
                               range: .init(location: 4, length: 12), color: .peach, comment: "On the exam")
        note.captionMarks = [mark]
        #expect(mark.text(in: line) == "mitochondria")
        #expect(mark.tags == ["#exam"])
        #expect(note.quoteMarkdown(mark) == "> “mitochondria”\n> — Live, 14:02\nOn the exam")
        #expect(note.citation(mark) == "“mitochondria” (Lecture 9, 14:02)")
    }

    @Test func recoloringSwapsTheColorTag() {
        var mark = CaptionMark(kind: .moment, lineID: line.id, time: 0, color: .yellow)
        mark.addTag("cells")
        mark.recolor(.blue)
        #expect(mark.tags == ["#definition", "#cells"])
        #expect(QuickMark.title(.blue) == "Definition")
    }

    @Test func fixingACaptionKeepsHighlightsInside() {
        var mark = CaptionMark(kind: .highlight, lineID: line.id, time: 0, range: .init(location: 40, length: 15), color: .green)
        mark.clamp(to: "The mitochondria make energy.")
        #expect(mark.range == nil)
        var short = CaptionMark(kind: .highlight, lineID: line.id, time: 0, range: .init(location: 4, length: 40), color: .green)
        short.clamp(to: "The mitochondria make energy.")
        #expect(short.range == .init(location: 4, length: 25))
    }

    @Test func filterMatchesColorTagAndText() {
        let mark = CaptionMark(kind: .highlight, lineID: line.id, time: 0, color: .peach)
        var f = CaptionMarkFilter()
        #expect(f.includes(mark, text: line.text))
        f.colors = [.blue]
        #expect(!f.includes(mark, text: line.text))
        f = CaptionMarkFilter(query: "usable", colors: [.peach], tags: ["#exam"])
        #expect(f.includes(mark, text: line.text))
        f.query = "chloroplast"
        #expect(!f.includes(mark, text: line.text))
    }

    @Test func findHitsEveryMatchCaseInsensitive() {
        let other = CaptionLine(start: 900, text: "Energy, energy, ENERGY.")
        let hits = TranscriptFind.hits("energy", in: [line, other])
        #expect(hits.count == 4)
        #expect(hits[1].lineID == other.id && hits[1].range == NSRange(location: 0, length: 6))
        #expect(TranscriptFind.hits("  ", in: [line]).isEmpty)
    }

    @Test func notesSavedBeforeMarksStillLoad() throws {
        var note = Note()
        note.transcript = [line]
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(note)) as! [String: Any]
        json.removeValue(forKey: "captionMarks")
        let back = try JSONDecoder().decode(Note.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.captionMarks.isEmpty && back.transcript == note.transcript)
        note.captionMarks = [CaptionMark(kind: .moment, lineID: line.id, time: 842, color: .purple)]
        #expect(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note)).captionMarks == note.captionMarks)
    }
}
