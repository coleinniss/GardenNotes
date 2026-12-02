//  SamplePDF.swift
//  A short PDF written on first use so the sample "Ch. 7 Cellular respiration" note has a real file to show.

import Foundation
import CoreGraphics
import CoreText
import PDFKit

enum SamplePDF {
    static let noteTitle = "Ch. 7 Cellular respiration"
    static let fileName = "sample-ch7-cellular-respiration-v2.pdf"

    private static let pages: [(String, String)] = [
        ("Chapter 7  Cellular respiration",
         "Cellular respiration releases the energy stored in glucose and stores it as ATP. It happens in three stages: glycolysis, the citric acid (Krebs) cycle, and oxidative phosphorylation.\n\nGlycolysis takes place in the cytoplasm and splits one glucose into two pyruvate, for a net gain of 2 ATP and 2 NADH. It does not need oxygen."),
        ("7.2  The citric acid cycle",
         "In the mitochondrial matrix, pyruvate is converted to acetyl CoA, which enters the citric acid cycle. Each turn releases CO₂ and loads the electron carriers NADH and FADH₂.\n\nThe cycle itself makes only a little ATP; most of its value is in the electrons it hands on."),
        ("7.3  Oxidative phosphorylation",
         "The electron transport chain in the inner mitochondrial membrane passes electrons from NADH and FADH₂ to oxygen, pumping protons across the membrane.\n\nATP synthase uses that proton gradient to make most of the cell’s ATP. Without oxygen, cells fall back on fermentation, which yields far less ATP per glucose."),
    ]

    /// The attachment for the sample note, writing the PDF if it isn't there yet.
    static func attachment() -> Attachment? {
        guard let url = AttachmentStore.directory?.appendingPathComponent(fileName) else { return nil }
        if !FileManager.default.fileExists(atPath: url.path) { write(to: url) }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        addOutlineIfMissing(at: url)
        var attachment = Attachment(title: noteTitle, fileName: fileName, pageCount: pages.count)
        attachment.annotations = annotations
        return attachment
    }

    /// Sample marks, like the Figma reader frames. Text marks find their place on the page the first time the PDF opens.
    static var annotations: [ReaderAnnotation] {
        [
            ReaderAnnotation(kind: .highlight, color: .yellow, page: 0, quote: "It does not need oxygen.",
                             comment: "Read 7.2 before Thursday.", tags: ["#question"]),
            ReaderAnnotation(kind: .note, color: .purple, page: 1, rects: [CGRect(x: 548, y: 690, width: 20, height: 20)],
                             comment: "Check the 2019 review they cite here.", tags: ["#cite"]),
            ReaderAnnotation(kind: .highlight, color: .peach, page: 2, quote: "pumping protons across the membrane",
                             comment: "Same idea Dr. Reyes said at 14:11.", tags: ["#exam", "#class/bio/cells"]),
            ReaderAnnotation(kind: .underline, color: .blue, page: 2,
                             quote: "ATP synthase uses that proton gradient to make most of the cell’s ATP.", tags: ["#definition"]),
        ]
    }

    /// Bookmarks for the Outline tab.
    private static func addOutlineIfMissing(at url: URL) {
        guard let doc = PDFDocument(url: url), doc.outlineRoot == nil else { return }
        let root = PDFOutline()
        for (i, (title, _)) in pages.enumerated() {
            guard let page = doc.page(at: i) else { continue }
            let item = PDFOutline()
            item.label = title
            item.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: page.bounds(for: .cropBox).maxY))
            root.insertChild(item, at: root.numberOfChildren)
        }
        doc.outlineRoot = root
        doc.write(to: url)
    }

    private static func write(to url: URL) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        let titleFont = CTFontCreateWithName("Helvetica-Bold" as CFString, 24, nil)
        let bodyFont = CTFontCreateWithName("Helvetica" as CFString, 13, nil)
        let ink = CGColor(gray: 0.12, alpha: 1)
        for (title, body) in pages {
            ctx.beginPDFPage(nil)
            let text = NSMutableAttributedString(string: title + "\n\n", attributes: [
                .init(kCTFontAttributeName as String): titleFont, .init(kCTForegroundColorAttributeName as String): ink])
            text.append(NSAttributedString(string: body, attributes: [
                .init(kCTFontAttributeName as String): bodyFont, .init(kCTForegroundColorAttributeName as String): ink]))
            let framesetter = CTFramesetterCreateWithAttributedString(text)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0),
                                                 CGPath(rect: box.insetBy(dx: 72, dy: 72), transform: nil), nil)
            CTFrameDraw(frame, ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }
}
