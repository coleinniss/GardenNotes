import Testing
import Foundation
import CaptionNotesUI
@testable import CaptionNotes

/// The live redesign, step 5: your own codebooks.
struct CodebookTests {
    @Test func startsWithJustTheSixColors() {
        let library = CodebookLibrary()
        #expect(library.all.map(\.name) == ["Six colors"])
        #expect(library.selected == .sixColors)
    }

    @Test func aNewPresetIsACopyAndBecomesTheOneInUse() {
        var library = CodebookLibrary()
        let book = library.addPreset(named: "Interviews")
        #expect(book.codes == Codebook.sixColors.codes)
        #expect(library.selected.name == "Interviews")
        #expect(library.addPreset(named: "Interviews").name == "Interviews 2")
    }

    @Test func theBuiltInPresetCantBeChanged() {
        var library = CodebookLibrary()
        library.updateCodes(of: "Six colors") { $0.removeAll() }
        library.renamePreset("Six colors", to: "Mine")
        library.deletePreset("Six colors")
        #expect(library.all == [.sixColors])
    }

    @Test func codesCanBeAddedRenamedAndRemoved() throws {
        var library = CodebookLibrary()
        library.addPreset(named: "Interviews")
        library.updateCodes(of: "Interviews") { $0 = [Code(name: "Pain point", tag: "pain", color: .pink)] }
        library.updateCodes(of: "Interviews") { $0.append(CodebookLibrary.newCode(in: $0)) }
        let codes = library.selected.codes
        #expect(codes.map(\.tag) == ["#pain", "#code"])
        #expect(codes[1].color != .pink) // the next unused color
        library.updateCodes(of: "Interviews") { $0.remove(at: 0) }
        #expect(library.selected.codes.map(\.tag) == ["#code"])
    }

    @Test func renamingKeepsItSelectedAndRefusesTakenNames() {
        var library = CodebookLibrary()
        library.addPreset(named: "A"); library.addPreset(named: "B")
        library.renamePreset("B", to: "A")
        #expect(library.selected.name == "B")
        library.renamePreset("B", to: "Interviews")
        #expect(library.selected.name == "Interviews")
    }

    @Test func deletingTheOneInUseFallsBackToTheSixColors() {
        var library = CodebookLibrary()
        library.addPreset(named: "Interviews")
        library.deletePreset("Interviews")
        #expect(library.selected == .sixColors)
    }

    @Test func itIsSavedAndLoadedBack() throws {
        let defaults = try #require(UserDefaults(suiteName: "codebook-tests-\(UUID())"))
        var library = CodebookLibrary()
        library.addPreset(named: "Interviews")
        library.updateCodes(of: "Interviews") { $0 = [Code(name: "Pain point", tag: "pain", color: .pink)] }
        library.save(defaults)
        #expect(CodebookLibrary.load(defaults) == library)
        #expect(Codebook.code(forTag: "#PAIN")?.color == .pink) // quotes coded with it draw in its color
    }
}
