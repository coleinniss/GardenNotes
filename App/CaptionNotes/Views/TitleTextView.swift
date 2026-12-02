//  TitleTextView.swift
//  The note title on iPad: a wrapping text view that uses the note's edit history for undo.
//  SwiftUI's TextField keeps its own undo, so ⌘Z in the title would only undo title typing and never
//  reach the note (and didn't always arrive at all). On Mac the menu's ⌘Z wins, so the Mac keeps TextField.

#if os(iOS)
import SwiftUI
import UIKit
import CaptionNotesUI

struct TitleTextView: UIViewRepresentable {
    /// A plain value (not a Binding), so SwiftUI sees when undo changes it and updates the view.
    var text: String
    var onChange: (String) -> Void
    /// Bump to put the caret in the title.
    var focusToken: Int
    var undoManager: UndoManager?
    /// Return moves on to the note text.
    /// The headings font (Settings › Typography).
    var design: FontChoice = .rounded
    var onReturn: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> TitleUITextView {
        let tv = TitleUITextView()
        tv.delegate = context.coordinator
        tv.text = text
        tv.historyUndoManager = undoManager
        tv.updatePlaceholder()
        context.coordinator.lastFocusToken = focusToken
        return tv
    }

    func updateUIView(_ tv: TitleUITextView, context: Context) {
        tv.setDesign(design)
        context.coordinator.parent = self
        tv.historyUndoManager = undoManager
        if tv.text != text {
            // Setting the caret too tells the keyboard the text changed underneath it. Without it, the keyboard
            // still holds the word just typed and puts it back right after an undo.
            tv.inputDelegate?.textWillChange(tv)
            tv.text = text
            tv.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            tv.inputDelegate?.textDidChange(tv)
            tv.updatePlaceholder()
            tv.invalidateIntrinsicContentSize()
        }
        if focusToken != context.coordinator.lastFocusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async { tv.becomeFirstResponder() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TitleUITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 600
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fit.height))
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TitleTextView
        var lastFocusToken = 0
        init(_ parent: TitleTextView) { self.parent = parent }

        func textViewDidChange(_ tv: UITextView) {
            (tv as? TitleUITextView)?.updatePlaceholder()
            tv.invalidateIntrinsicContentSize()
            parent.onChange(tv.text)
        }

        func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard PasteMarkdown.hasLineBreak(text) else { return true }
            // A title is one paragraph: Return goes to the note text. Pasting several lines keeps the first as the
            // title and moves the rest into the note (the editor splits it).
            if text == "\n" { parent.onReturn(); return false }
            parent.onChange((tv.text as NSString).replacingCharacters(in: range, with: text))
            return false
        }
    }
}

final class TitleUITextView: UITextView {
    var historyUndoManager: UndoManager?
    override var undoManager: UndoManager? { historyUndoManager ?? super.undoManager }

    // Right after typing, UIKit's own typing undo answers ⌘Z before the undo manager is asked.
    // These key commands come first, so ⌘Z / ⇧⌘Z always step through the note's history.
    override var keyCommands: [UIKeyCommand]? {
        let undo = UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoNote))
        let redo = UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(redoNote))
        undo.wantsPriorityOverSystemBehavior = true
        redo.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [undo, redo]
    }

    @objc private func undoNote() { historyUndoManager?.undo() }
    @objc private func redoNote() { historyUndoManager?.redo() }

    private let placeholder = UILabel()
    private var design: FontChoice?

    func setDesign(_ choice: FontChoice) {
        guard choice != design else { return }
        design = choice
        let base = UIFont.systemFont(ofSize: 28, weight: .bold)
        let styled = base.fontDescriptor.withDesign(choice.systemDesign).map { UIFont(descriptor: $0, size: 28) } ?? base
        font = UIFontMetrics(forTextStyle: .title1).scaledFont(for: styled)
        placeholder.font = font
    }

    init() {
        super.init(frame: .zero, textContainer: nil)
        setDesign(.rounded)
        adjustsFontForContentSizeCategory = true
        textColor = UIColor(CNColor.textPrimary)
        backgroundColor = .clear
        isScrollEnabled = false
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        returnKeyType = .next
        smartQuotesType = .no
        accessibilityLabel = "Title"
        setContentCompressionResistancePriority(.required, for: .vertical)

        placeholder.text = "Title"
        placeholder.font = font
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.textColor = UIColor(CNColor.textTertiary)
        placeholder.isAccessibilityElement = false
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.leadingAnchor.constraint(equalTo: leadingAnchor),
            placeholder.topAnchor.constraint(equalTo: topAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func updatePlaceholder() { placeholder.isHidden = !text.isEmpty }
}
#endif
