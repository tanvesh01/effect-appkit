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
        let draw = node.style?.editorBackgroundHidden != true
        if scroll.drawsBackground != draw { scroll.drawsBackground = draw }
        if input.drawsBackground != draw { input.drawsBackground = draw }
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
    private var prompt = ""
    private var appliedTextInset: CGFloat?
    #if os(macOS)
    private lazy var nativeGeometry = (textContainerInset, textContainer?.lineFragmentPadding ?? 0)
    #else
    private lazy var nativeGeometry = (textContainerInset, textContainer.lineFragmentPadding)
    private lazy var nativeBackground = backgroundColor
    #endif

    private func updateTextInset(_ points: CGFloat?) {
        guard points != appliedTextInset else { return }
        appliedTextInset = points
        let (nativeInset, nativePadding) = nativeGeometry
        // Custom points measure to the text, not to TextKit's extra line fragment padding.
        #if os(macOS)
        textContainer?.lineFragmentPadding = points == nil ? nativePadding : 0
        textContainerInset = points.map { NSSize(width: $0, height: $0) } ?? nativeInset
        #else
        textContainer.lineFragmentPadding = points == nil ? nativePadding : 0
        textContainerInset = points.map { UIEdgeInsets(top: $0, left: $0, bottom: $0, right: $0) } ?? nativeInset
        #endif
        invalidatePrompt()
    }

    func update(from node: NativeNode, isEnabled: Bool) {
        if self.node !== node { appliedFocusRevision = 0 }
        self.node = node
        updateTextInset(node.style?.textInset)
        #if !os(macOS)
        let systemColor = nativeBackground
        let color = node.style?.editorBackgroundHidden == true ? UIColor.clear : systemColor
        if backgroundColor != color { backgroundColor = color }
        #endif
        // A representable can remain first responder while the inspector blocks SwiftUI hits.
        if isEditable != isEnabled { isEditable = isEnabled }
        reconcile(node.text)
        if !prompt.utf8.elementsEqual(node.placeholder.utf8) {
            prompt = node.placeholder
            invalidatePrompt()
        }
        applyFocus(revision: node.focusRevision)
    }

    // Paint the prompt outside text storage so selection, IME and accessibility value see only the draft.
    override func draw(_ rect: CGRect) {
        super.draw(rect)
        guard contents.isEmpty, !prompt.isEmpty, let font else { return }
        #if os(macOS)
        let origin = textContainerOrigin
        let padding = textContainer?.lineFragmentPadding ?? 0
        let color = NSColor.placeholderTextColor
        #else
        let origin = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let padding = textContainer.lineFragmentPadding
        let color = UIColor.placeholderText
        #endif
        let x = origin.x + padding
        let area = CGRect(x: x, y: origin.y, width: max(0, bounds.width - 2 * x), height: bounds.height)
        (prompt as NSString).draw(in: area, withAttributes: [.font: font, .foregroundColor: color])
    }

    private func invalidatePrompt() {
        #if os(macOS)
        needsDisplay = true
        #else
        setNeedsDisplay()
        #endif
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
        if !prompt.isEmpty { invalidatePrompt() }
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
        if !prompt.isEmpty { invalidatePrompt() }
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
