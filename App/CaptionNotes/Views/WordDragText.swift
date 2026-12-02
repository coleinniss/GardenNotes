//  WordDragText.swift
//  The selected caption line, as text you choose words in by dragging across them (mouse or finger).
//  The choice snaps to whole words; then a color or a mark (Question, Exam…) applies to just those words.

import SwiftUI
import CaptionNotesUI

struct WordDragText {
    let text: String
    let size: CGFloat
    /// Word highlights already on the line.
    let highlights: [(NSRange, HighlightColor)]
    let chosen: NSRange?
    let onChoose: (NSRange?) -> Void
    /// A click or tap that chose no words (the live redesign: it takes the whole line).
    var onTap: (() -> Void)? = nil

    var attributed: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = size * 0.25
        let out = NSMutableAttributedString(string: text, attributes: [
            .font: NoteFonts.font(size, .medium, .rounded),
            .foregroundColor: PlatformColor(CNColor.textPrimary),
            .paragraphStyle: paragraph,
        ])
        let length = (text as NSString).length
        for (range, color) in highlights where NSMaxRange(range) <= length {
            out.addAttributes([.backgroundColor: PlatformColor(color.fill),
                               .foregroundColor: PlatformColor(Color.black.opacity(0.85))], range: range)
        }
        if let chosen, NSMaxRange(chosen) <= length {
            out.addAttributes([.backgroundColor: PlatformColor(CNColor.accentSubtle),
                               .underlineStyle: NSUnderlineStyle.single.rawValue], range: chosen)
        }
        return out
    }

    func height(for width: CGFloat) -> CGFloat {
        ceil(attributed.boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height) + 2
    }

    final class Coordinator: NSObject {
        var parent: WordDragText
        var anchor: Int?
        var applying = false
        var shown: (String, NSRange?)?
        init(_ parent: WordDragText) { self.parent = parent }

        func report(_ range: NSRange) {
            guard !applying else { return }
            parent.onChoose(range.length > 0 ? range : nil)
        }

        #if os(macOS)
        /// Draw the words chosen now and drop the text view's own selection (it only stands in during a drag).
        func restyle(_ tv: NSTextView) {
            applying = true
            defer { applying = false }
            tv.textStorage?.setAttributedString(parent.attributed)
            shown = (parent.text, parent.chosen)
            tv.setSelectedRange(NSRange(location: 0, length: 0))
        }
        #endif
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
}

#if os(macOS)
extension WordDragText: NSViewRepresentable {
    /// Reports a click that ended without choosing any words. NSTextView tracks a drag inside mouseDown,
    /// so when super returns the drag is over.
    final class ClickTextView: NSTextView {
        var onClick: (() -> Void)?
        /// A drag across words just ended.
        var onDragEnd: (() -> Void)?
        override func mouseDown(with event: NSEvent) {
            super.mouseDown(with: event)
            if selectedRange().length == 0 { onClick?() } else { onDragEnd?() }
        }
    }

    func makeNSView(context: Context) -> NSTextView {
        let tv = ClickTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.selectedTextAttributes = [.backgroundColor: NSColor(CNColor.accentSubtle), .underlineStyle: NSUnderlineStyle.single.rawValue]
        tv.delegate = context.coordinator
        // Once the drag ends (and the choice has reached SwiftUI), draw the choice ourselves and let go of the
        // native selection, so it can't linger after the choice moves elsewhere.
        let c = context.coordinator
        tv.onDragEnd = { [weak c, weak tv] in DispatchQueue.main.async { if let c, let tv { c.restyle(tv) } } }
        tv.setAccessibilityLabel("Caption. Drag across words to choose some.")
        return tv
    }

    func updateNSView(_ tv: NSTextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        (tv as? ClickTextView)?.onClick = onTap
        c.applying = true
        defer { c.applying = false }
        // While dragging in this line, the selection itself shows the choice; restyling then would break the drag.
        // (A drag in another line doesn't count: this one must still let go of its old choice.)
        let dragging = NSEvent.pressedMouseButtons & 1 != 0 && tv.window?.firstResponder === tv
        if tv.string != text || (!dragging && (c.shown?.0 != text || c.shown?.1 != chosen)) {
            tv.textStorage?.setAttributedString(attributed)
            c.shown = (text, chosen)
            if !dragging { tv.setSelectedRange(NSRange(location: 0, length: 0)) }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 400
        return CGSize(width: width, height: height(for: width))
    }
}

extension WordDragText.Coordinator: NSTextViewDelegate {
    /// Dragging selects by whole words.
    func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange,
                  toCharacterRange new: NSRange) -> NSRange {
        new.length > 0 ? CaptionAnnotator.wholeWords(new, in: textView.string) : new
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let tv = notification.object as? NSTextView else { return }
        report(tv.selectedRange())
    }
}
#else
extension WordDragText: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.delegate = context.coordinator
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // A sideways finger drag chooses words; an up-and-down one still scrolls the captions.
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(WordDragText.Coordinator.drag(_:)))
        pan.delegate = context.coordinator
        tv.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(WordDragText.Coordinator.tap(_:)))
        tv.addGestureRecognizer(tap)
        tv.accessibilityLabel = "Caption"
        tv.accessibilityHint = "Drag sideways across words to choose some."
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        c.applying = true
        defer { c.applying = false }
        if c.shown?.0 != text || c.shown?.1 != chosen {
            tv.attributedText = attributed
            c.shown = (text, chosen)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 400
        return CGSize(width: width, height: height(for: width))
    }
}

extension WordDragText.Coordinator: UITextViewDelegate, UIGestureRecognizerDelegate {
    func textViewDidChangeSelection(_ tv: UITextView) {
        let r = tv.selectedRange
        report(r.length > 0 ? CaptionAnnotator.wholeWords(r, in: tv.text) : r)
    }

    private func index(at point: CGPoint, in tv: UITextView) -> Int {
        var fraction: CGFloat = 0
        let i = tv.layoutManager.characterIndex(for: point, in: tv.textContainer, fractionOfDistanceBetweenInsertionPoints: &fraction)
        return fraction > 0.5 ? i + 1 : i
    }

    @objc func tap(_ g: UITapGestureRecognizer) {
        if g.state == .ended { parent.onTap?() }
    }

    @objc func drag(_ pan: UIPanGestureRecognizer) {
        guard let tv = pan.view as? UITextView else { return }
        let here = index(at: pan.location(in: tv), in: tv)
        switch pan.state {
        case .began: anchor = here
        case .changed, .ended:
            guard let anchor else { return }
            let raw = NSRange(location: min(anchor, here), length: abs(here - anchor))
            let r = CaptionAnnotator.wholeWords(raw.length > 0 ? raw : NSRange(location: raw.location, length: 1), in: tv.text)
            report(r)
            if pan.state == .ended { self.anchor = nil }
        default: anchor = nil
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer else { return true }
        let v = pan.velocity(in: pan.view)
        return abs(v.x) > abs(v.y)
    }

    /// The captions' scroll view waits to see whether this is a sideways (choosing) drag.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        g is UIPanGestureRecognizer && other.view is UIScrollView && other is UIPanGestureRecognizer && !(other.view is UITextView)
    }
}
#endif
