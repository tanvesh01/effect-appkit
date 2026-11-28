import AppKit

/// An explicit input region: controls nested in it retain their normal hit targets and key handling.
@MainActor final class WorkspaceInputArea: NSView, WorkspaceContainer, WorkspaceProperties, WorkspaceEventSource, NSDraggingSource {
    private let stack = NSStackView()
    private var tracking: NSTrackingArea?
    private var dragText: String?
    private var resizing = false
    weak var userFiles: UserFileGrants?
    var emit: ((String, Any) -> Void)?
    var events: Set<String> = [] {
        didSet {
            guard oldValue != events else { return }
            updateTrackingAreas()
            if events.contains("drop") { registerForDraggedTypes([.fileURL, .string]) }
            else if events.contains("fileDrop"), userFiles != nil { registerForDraggedTypes([.fileURL]) }
            else { unregisterDraggedTypes() }
        }
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { events.contains("key") }
    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .vertical
        WorkspaceLayout.pin(stack, to: self)
    }
    required init?(coder: NSCoder) { nil }
    func insertWorkspaceChild(_ view: NSView, before: NSView?) throws { try WorkspaceLayout.insert(view, into: stack, before: before) }
    func removeWorkspaceChild(_ view: NSView) { view.removeFromSuperview() }
    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        guard key == "label" || key == "dragText" else { return false }
        let value = try JSONDecoder().decode(String?.self, from: Data(json.utf8))
        if key == "label" { setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(value) }
        else { dragText = value }
        return true
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === stack || hit is NSImageView { return self }
        if let label = hit as? NSTextField, !label.isSelectable, !label.isEditable { return self }
        return hit
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking); self.tracking = nil }
        guard events.contains("hover") || events.contains("pointer") else { return }
        var options: NSTrackingArea.Options = [.activeInKeyWindow, .inVisibleRect]
        if events.contains("hover") { options.insert(.mouseEnteredAndExited) }
        if events.contains("pointer") { options.insert(.mouseMoved) }
        let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        tracking = area; addTrackingArea(area)
    }
    override func mouseEntered(with event: NSEvent) { emit?("hover", true) }
    override func mouseExited(with event: NSEvent) { emit?("hover", false) }
    private func modifiers(_ event: NSEvent) -> [String: Any] {
        let m = event.modifierFlags
        return ["command": m.contains(.command), "shift": m.contains(.shift), "option": m.contains(.option), "control": m.contains(.control)]
    }
    private func pointer(_ phase: String, _ event: NSEvent) {
        guard events.contains("pointer") else { return }
        let point = convert(event.locationInWindow, from: nil)
        var data = modifiers(event); data["phase"] = phase; data["x"] = point.x; data["y"] = point.y
        data["button"] = event.buttonNumber; data["clicks"] = phase == "move" ? 0 : event.clickCount
        emit?("pointer", data)
    }
    override func mouseDown(with event: NSEvent) {
        if acceptsFirstResponder { window?.makeFirstResponder(self) }
        pointer("down", event)
    }
    override func mouseUp(with event: NSEvent) { pointer("up", event) }
    override func mouseMoved(with event: NSEvent) { pointer("move", event) }
    override func mouseDragged(with event: NSEvent) {
        pointer("drag", event)
        guard let dragText, !dragText.isEmpty, window != nil else { return }
        let item = NSDraggingItem(pasteboardWriter: dragText as NSString)
        let icon = NSWorkspace.shared.icon(for: .plainText)
        item.setDraggingFrame(NSRect(origin: convert(event.locationInWindow, from: nil), size: NSSize(width: 32, height: 32)), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    private func key(_ phase: String, _ event: NSEvent) {
        var data = modifiers(event); data["phase"] = phase; data["characters"] = event.characters ?? ""
        data["code"] = Int(event.keyCode); data["repeat"] = event.isARepeat
        emit?("key", data)
    }
    override func keyDown(with event: NSEvent) {
        guard events.contains("key") else { super.keyDown(with: event); return }
        key("down", event)
        if event.keyCode == 48 { interpretKeyEvents([event]) } // Leave keyboard traversal to AppKit.
    }
    override func keyUp(with event: NSEvent) {
        if events.contains("key") { key("up", event) } else { super.keyUp(with: event) }
    }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        guard changed, events.contains("resize"), !resizing else { return }
        resizing = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizing = false
            if self.window != nil, self.events.contains("resize") { self.emit?("resize", ["width": self.bounds.width, "height": self.bounds.height]) }
        }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSourceOperationMask.contains(.copy) else { return [] }
        let board = sender.draggingPasteboard
        if events.contains("fileDrop"), userFiles != nil, board.availableType(from: [.fileURL]) != nil { return .copy }
        return events.contains("drop") && board.availableType(from: [.fileURL, .string]) != nil ? .copy : []
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !draggingEntered(sender).isEmpty else { return false }
        return acceptDrop(sender.draggingPasteboard)
    }

    func acceptDrop(_ pasteboard: NSPasteboard) -> Bool {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if events.contains("fileDrop"), let files = userFiles, let url = urls.first, let emit {
            guard let grant = try? files.grant(url) else { return false }
            emit("fileDrop", grant)
            if !events.contains("drop") { return true }
        }
        guard events.contains("drop") else { return false }
        let text = pasteboard.string(forType: .string)
        guard !urls.isEmpty || text != nil else { return false }
        emit?("drop", ["files": urls.map(\.absoluteString), "text": text as Any? ?? NSNull()]); return true
    }
}
