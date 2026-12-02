import Testing
import Foundation
@testable import CaptionNotes

struct TypographyTests {
    @Test func savesAndLoadsThroughAppStorageString() throws {
        var t = Typography()
        t.textFont = .serif
        t.fontSize = 20
        t.paragraphIndent = 1.5
        let restored = try #require(Typography(rawValue: t.rawValue))
        #expect(restored == t)
    }

    @Test func missingOrUnknownValuesFallBackToDefaults() throws {
        let t = try #require(Typography(rawValue: #"{"fontSize": 22, "textFont": "comic-sans"}"#))
        #expect(t.fontSize == 22)
        #expect(t.textFont == .rounded)
        #expect(t.lineHeight == 1.5)
    }

    @Test func columnFollowsLineWidth() {
        var t = Typography()
        #expect(t.columnWidth == 816)       // 48 em × 17 pt
        t.lineWidth = 20
        #expect(t.columnWidth == 480)       // never narrower than 480
        #expect(Typography.em(0.5) == "0.5 em")
    }
}

struct MoreToolsTests {
    @Test func numberedListsContinueAndToggleOff() {
        let text = "1. Glycolysis\nKrebs"
        let start = (text as NSString).length
        let prefix = TextEditing.numberedPrefix(in: text, selection: start..<start)
        #expect(prefix == "2. ")
        let edit = TextEditing.setLinePrefix(prefix, in: text, selection: start..<start)
        #expect(edit.text == "1. Glycolysis\n2. Krebs")
        let off = TextEditing.setLinePrefix("1. ", in: edit.text, selection: start..<start)
        #expect(off.text == "1. Glycolysis\nKrebs")
    }

    @Test func quoteAndBulletReplaceEachOther() {
        let quoted = TextEditing.setLinePrefix("> ", in: "- Idea", selection: 0..<0)
        #expect(quoted.text == "> Idea")
        #expect(TextEditing.setLinePrefix("> ", in: quoted.text, selection: 0..<0).text == "Idea")
    }
}
