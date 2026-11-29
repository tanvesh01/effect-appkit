import AppKit

private final class FormTextView: NSTextView {
    var placeholder = "" { didSet { needsDisplay = true } }
    var submit: (() -> Void)?
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, !placeholder.isEmpty {
            let point = NSPoint(x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0), y: textContainerOrigin.y)
            (placeholder as NSString).draw(at: point, withAttributes: [.font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                                                                       .foregroundColor: NSColor.placeholderTextColor])
        }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.keyCode == 36,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, !hasMarkedText() {
            submit?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Keeps AppKit in charge of field editors, secure entry, text services, and composition.
@MainActor
final class FormInput: NSObject, NSTextFieldDelegate, NSTextViewDelegate, NSSearchFieldDelegate {
    let view: NSView
    let responder: NSView
    private let field: NSTextField?
    private let area: FormTextView?
    private var editor: NSTextView? { area ?? field?.currentEditor() as? NSTextView }
    var send: ((String, Any) -> Void)?
    private var modelValue = ""
    private var modelSelection = NSRange(location: 0, length: 0)
    // If the model later accepts an edit that we rolled back, restore its post-edit range.
    private var rejectedEdit: (value: String, range: NSRange)?
    private var requestedSelection: NSRange?
    private var applying = false
    private var markedValue: String?
    private var checkingComposition = false
    private var disabled = false
    private var readOnly = false

    init(_ kind: String) {
        if kind == "textArea" {
            let text = FormTextView()
            text.isRichText = false
            text.allowsUndo = true
            text.font = .systemFont(ofSize: NSFont.systemFontSize)
            text.isVerticallyResizable = true
            text.isHorizontallyResizable = false
            text.autoresizingMask = [.width]
            text.textContainer?.widthTracksTextView = true
            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .bezelBorder
            scroll.documentView = text
            scroll.heightAnchor.constraint(equalToConstant: 64).isActive = true
            view = scroll; responder = text; area = text; field = nil
        } else {
            let control: NSTextField = kind == "secureField" ? NSSecureTextField() : kind == "searchField" ? NSSearchField() : NSTextField()
            control.usesSingleLineMode = true
            if kind == "secureField" { control.setAccessibilitySubrole(.secureTextField) }
            if kind == "searchField" { control.setAccessibilitySubrole(.searchField) }
            view = ControlGlass(control); responder = control; field = control; area = nil
        }
        super.init()
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 210).isActive = true
        field?.delegate = self
        area?.delegate = self
        area?.submit = { [weak self] in if let self { self.send?("submit", self.area?.string ?? "") } }
    }

    private func rangePayload(_ range: NSRange) -> [String: Int] { ["start": range.location, "end": NSMaxRange(range)] }

    func selectionChanged(in text: NSTextView) {
        guard !applying, text === editor else { return }
        if text.hasMarkedText() { edited() }
        let range = text.selectedRange()
        if text.string.utf16.elementsEqual(modelValue.utf16), !text.hasMarkedText() { modelSelection = range }
        send?("selectionChange", rangePayload(range))
    }

    private func select(_ range: NSRange, in text: NSTextView) {
        let length = (text.string as NSString).length
        let start = min(range.location, length), end = min(NSMaxRange(range), length)
        let clamped = NSRange(location: start, length: end - start)
        if clamped != text.selectedRange() { text.setSelectedRange(clamped) }
        modelSelection = clamped
    }

    func applyRequestedSelection() {
        guard let range = requestedSelection, let text = editor, !text.hasMarkedText() else { return }
        requestedSelection = nil
        select(range, in: text)
    }

    /// NSTextView and Effect UI both index selection endpoints in UTF-16 code units.
    private func mappedSelection(_ selection: NSRange, from old: String, to new: String) -> NSRange {
        let source = old.utf16, target = new.utf16
        let oldCount = source.count, newCount = target.count
        if selection.length == 0 && selection.location == oldCount {
            return NSRange(location: newCount, length: 0)
        }
        var prefix = 0
        for (a, b) in zip(source, target) {
            guard a == b else { break }
            prefix += 1
        }
        if NSMaxRange(selection) <= prefix { return selection }
        let limit = min(oldCount, newCount) - prefix
        var suffix = 0
        for (a, b) in zip(source.reversed(), target.reversed()) {
            guard suffix < limit, a == b else { break }
            suffix += 1
        }
        func offset(_ i: Int) -> Int {
            if i <= prefix { return i }
            let trailing = oldCount - i
            return trailing <= suffix ? newCount - trailing : min(i, newCount - suffix)
        }
        let start = offset(selection.location)
        return NSRange(location: start, length: offset(NSMaxRange(selection)) - start)
    }

    func set(_ key: String, _ value: String) -> Bool {
        switch key {
        case "value":
            // Never replace live marked text, even for unrelated model redraws. A final edit
            // sends the committed value and JS reconciles it with the latest model value.
            guard editor?.hasMarkedText() != true else { return true }
            applying = true
            let before = editor?.selectedRange()
            defer {
                applying = false
                if let after = editor?.selectedRange(), before != after { send?("selectionChange", rangePayload(after)) }
            }
            if let text = editor {
                let shown = text.string
                if !shown.utf16.elementsEqual(value.utf16) {
                    let range: NSRange
                    if text.window?.firstResponder !== text {
                        range = NSRange(location: value.utf16.count, length: 0)
                        rejectedEdit = nil
                    } else if value.utf16.elementsEqual(modelValue.utf16) {
                        let live = text.selectedRange()
                        rejectedEdit = (shown, live)
                        // A replacement leaves the caret after the inserted text;
                        // a forward delete leaves it at the start. A text service
                        // can instead edit elsewhere without using our selection.
                        let replacementEnd = NSMaxRange(modelSelection) + shown.utf16.count - value.utf16.count
                        if live.length == 0 && (live.location == replacementEnd || live.location == modelSelection.location) {
                            range = modelSelection
                        } else {
                            range = mappedSelection(live, from: shown, to: value)
                        }
                    } else if let edit = rejectedEdit, edit.value.utf16.elementsEqual(value.utf16) {
                        range = edit.range
                        rejectedEdit = nil
                    } else {
                        range = mappedSelection(text.selectedRange(), from: shown, to: value)
                        rejectedEdit = nil
                    }
                    text.string = value
                    select(range, in: text)
                } else { modelSelection = text.selectedRange() }
            } else if let field, !field.stringValue.utf16.elementsEqual(value.utf16) { field.stringValue = value }
            modelValue = value
            applyRequestedSelection()
        case "selection":
            struct Selection: Decodable { let start, end: Int }
            if let s = try? JSONDecoder().decode(Selection.self, from: Data(value.utf8)), s.start >= 0, s.end >= s.start {
                requestedSelection = NSRange(location: s.start, length: s.end - s.start)
            } else { requestedSelection = nil }
            applyRequestedSelection()
        case "placeholder":
            field?.placeholderString = value
            area?.placeholder = value
            area?.setAccessibilityPlaceholderValue(value)
        case "disabled", "readOnly":
            if key == "disabled" { disabled = value == "true" } else { readOnly = value == "true" }
            field?.isEnabled = !disabled
            field?.isEditable = !readOnly && !disabled
            field?.isSelectable = !disabled
            area?.isEditable = !readOnly && !disabled
            area?.isSelectable = !disabled
            area?.setAccessibilityEnabled(!disabled)
            if disabled, let window = responder.window, let editor, window.firstResponder === editor { window.makeFirstResponder(nil) }
        default: return false
        }
        return true
    }

    private func edited() {
        guard !applying else { return }
        rejectedEdit = nil
        let text = editor
        let marked = text?.hasMarkedText() == true
        if !marked { applyRequestedSelection() }
        let value = text?.string ?? field?.stringValue ?? ""
        if marked, let previous = markedValue, previous.utf16.elementsEqual(value.utf16) { return }
        markedValue = marked ? value : nil
        send?("edit", ["value": value, "selection": rangePayload(text?.selectedRange() ?? modelSelection), "composing": marked] as [String: Any])
        if marked { checkCompositionEnd() }
    }

    // NSTextInputClient.unmarkText() need not mutate the string or post didChangeText.
    // Only watch while marked text exists; normal typing has no polling or active timer.
    private func checkCompositionEnd() {
        guard !checkingComposition else { return }
        checkingComposition = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
            guard let self else { return }
            self.checkingComposition = false
            guard self.markedValue != nil else { return }
            self.edited()
            if self.markedValue != nil { self.checkCompositionEnd() }
        }
    }

    func controlTextDidChange(_ obj: Notification) { edited() }
    func textDidChange(_ notification: Notification) { edited() }
    func controlTextDidEndEditing(_ obj: Notification) { rejectedEdit = nil }
    func textDidEndEditing(_ notification: Notification) { rejectedEdit = nil }
    func controlTextDidBeginEditing(_ obj: Notification) { applyRequestedSelection() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() {
            send?("submit", textView.string)
            return true
        }
        return false
    }
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertTab(_:)) { textView.window?.selectNextKeyView(nil); return true }
        if commandSelector == #selector(NSResponder.insertBacktab(_:)) { textView.window?.selectPreviousKeyView(nil); return true }
        return false
    }
}
