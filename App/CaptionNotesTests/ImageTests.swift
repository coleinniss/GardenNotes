import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import CaptionNotes

struct ImageTests {
    private func png(width: Int, height: Int) -> Data {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.3, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    @Test func savesScaledDownAndFindsTheLine() throws {
        let name = try NoteImages.save(png(width: 4000, height: 1000))
        defer { NoteImages.url(name).map { try? FileManager.default.removeItem(at: $0) } }
        let url = try #require(NoteImages.url(name))
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 2400)

        let edit = NoteImages.insert(name, in: "Whiteboard from today:", selection: 22..<22)
        #expect(edit.text == "Whiteboard from today:\n![](\(name))\n")
        #expect(NoteImages.images(in: edit.text).map(\.fileName) == [name])
        #expect(NoteImages.remove(name, from: edit.text) == "Whiteboard from today:\n")
        let note = Note(title: "Lab", body: "![](\(name))\nAfter")
        #expect(note.snippet == "After")
    }

    @Test func refusesHugeAndUnreadableFiles() {
        #expect(throws: NoteImageError.tooLarge) { try NoteImages.save(Data(count: NoteImages.maxBytes + 1)) }
        #expect(throws: NoteImageError.unreadable) { try NoteImages.save(Data("not a picture".utf8)) }
    }

    @Test func fileNamesCannotLeaveTheFolder() {
        #expect(NoteImages.url("../secret.jpg") == nil)
        #expect(NoteImages.url(".hidden") == nil)
    }

    @Test func ocrTextGoesUnderTheImage() {
        let text = "Intro\n![](image-a.jpg)\nEnd"
        #expect(NoteImages.insertBelow("image-a.jpg", lines: ["ATP", "NADH"], in: text) == "Intro\n![](image-a.jpg)\nATP\nNADH\nEnd")
    }
}
