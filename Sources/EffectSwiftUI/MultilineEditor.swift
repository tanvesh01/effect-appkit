import SwiftUI
#if os(macOS)
import AppKit
private typealias PlatformTextView = NSTextView
#else
import UIKit
private typealias PlatformTextView = UITextView
#endif

@MainActor
struct MultilineEditor: View {
    let node: NativeNode

    var body: some View {
        NativeEditor(node: node)
            .frame(minHeight: 64, idealHeight: 96)
    }
}

@MainActor
private struct NativeEditor {
    let node: NativeNode
}

#if os(macOS)
extension NativeEditor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let input = EditorTextView(frame: scroll.contentView.bounds)
        input.isRichText = false
        input.allowsUndo = true
        input.isVerticallyResizable = true
        input.isHorizontallyResizable = false
        input.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.font = .systemFont(ofSize: NSFont.systemFontSize)
        scroll.documentView = input
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let input = scroll.documentView as! EditorTextView
        input.setAccessibilityLabel(node.controlLabel)
        input.setAccessibilityIdentifier(node.accessibilityIdentifier)
        input.update(from: node, isEnabled: context.environment.isEnabled)
    }
}
#else
extension NativeEditor: UIViewRepresentable {
    func makeUIView(context: Context) -> EditorTextView {
        let input = EditorTextView()
        input.delegate = input
        input.font = .preferredFont(forTextStyle: .body)
        input.adjustsFontForContentSizeCategory = true
        return input
    }

    func updateUIView(_ input: EditorTextView, context: Context) {
        input.accessibilityLabel = node.controlLabel
        input.accessibilityIdentifier = node.accessibilityIdentifier.isEmpty ? nil : node.accessibilityIdentifier
        input.update(from: node, isEnabled: context.environment.isEnabled)
    }
}
#endif

@MainActor
private final class EditorTextView: PlatformTextView {
    private weak var node: NativeNode?
    private var appliedFocusRevision: UInt = 0
    private var lastCommitted = ""
    private var insideInput = false

    func update(from node: NativeNode, isEnabled: Bool) {
        if self.node !== node { appliedFocusRevision = 0 }
        self.node = node
        // A representable can remain first responder while the inspector blocks SwiftUI hits.
        if isEditable != isEnabled { isEditable = isEnabled }
        reconcile(node.text)
        applyFocus(revision: node.focusRevision)
    }

    private func reconcile(_ value: String) {
        guard !insideInput, !isComposing, !value.utf8.elementsEqual(contents.utf8) else { return }
        lastCommitted = value
        let length = value.utf16.count
        func clamp(_ range: NSRange) -> NSRange {
            let start = min(range.location, length)
            return NSRange(location: start, length: min(range.length, length - start))
        }
        #if os(macOS)
        let ranges = selectedRanges.map { NSValue(range: clamp($0.rangeValue)) }
        string = value
        selectedRanges = ranges
        #else
        let range = clamp(selectedRange)
        text = value
        selectedRange = range
        #endif
    }

    private func applyFocus(revision: UInt) {
        guard let window, appliedFocusRevision != revision, isEditable || node?.wantsFocus != true else { return }
        appliedFocusRevision = revision
        node?.applyFocusRequest { focused in
            #if os(macOS)
            if focused { window.makeFirstResponder(self) }
            else if window.firstResponder === self { window.makeFirstResponder(nil) }
            #else
            if focused { becomeFirstResponder() }
            else if isFirstResponder { resignFirstResponder() }
            #endif
        }
    }

    // The input system can call unmarkText and notify changes *inside* a replacement.
    // Publish only the completed outer edit, never its intermediate candidate string.
    private func inputTransaction(_ edit: () -> Void) {
        let nested = insideInput
        insideInput = true
        edit()
        insideInput = nested
        publishCommittedEdit()
    }

    private func publishCommittedEdit() {
        guard !insideInput, !isComposing, let node else { return }
        let value = contents
        if !value.utf8.elementsEqual(lastCommitted.utf8) {
            lastCommitted = value
            node.editText(value)
        } else {
            // Cancelling composition can restore the old draft without a new edit.
            // Apply any controlled value that arrived while the mark was active.
            reconcile(node.text)
        }
    }

    #if os(macOS)
    private var contents: String { string }
    private var isComposing: Bool { hasMarkedText() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let node { applyFocus(revision: node.focusRevision) }
    }

    override func didChangeText() {
        super.didChangeText()
        publishCommittedEdit()
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        inputTransaction { super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange) }
    }

    override func unmarkText() {
        inputTransaction { super.unmarkText() }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        inputTransaction { super.insertText(string, replacementRange: replacementRange) }
    }

    private func handleSubmit(_ event: NSEvent) -> Bool {
        guard isEditable, window?.firstResponder === self, event.type == .keyDown,
              event.keyCode == 36 || event.keyCode == 76, // Return or keypad Enter
              event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command else { return false }
        if !isComposing, !event.isARepeat { node?.submitText(string) }
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleSubmit(event) || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !handleSubmit(event) { super.keyDown(with: event) }
    }
    #else
    private var contents: String { text }
    private var isComposing: Bool { markedTextRange != nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let node { applyFocus(revision: node.focusRevision) }
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        inputTransaction { super.setMarkedText(markedText, selectedRange: selectedRange) }
    }

    override func unmarkText() {
        inputTransaction { super.unmarkText() }
    }

    override func insertText(_ text: String) {
        inputTransaction { super.insertText(text) }
    }

    override var keyCommands: [UIKeyCommand]? {
        let submit = UIKeyCommand(input: "\r", modifierFlags: .command, action: #selector(submitDraft))
        submit.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [submit]
    }

    @objc private func submitDraft() {
        if isEditable, !isComposing { node?.submitText(text) }
    }
    #endif
}

#if !os(macOS)
extension EditorTextView: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { publishCommittedEdit() }
}
#endif
