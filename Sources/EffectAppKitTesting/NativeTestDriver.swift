import AppKit

/// All supplied criteria must match the same NSView. An id can be either its accessibility
/// identifier or its NSUserInterfaceItemIdentifier (the renderer's data-testid).
public struct NativeLocator: Decodable, CustomStringConvertible {
    fileprivate let role: String?
    fileprivate let label: String?
    fileprivate let id: String?

    public init(role: NSAccessibility.Role? = nil, label: String? = nil, id: String? = nil) {
        self.role = role?.rawValue
        self.label = label
        self.id = id
    }

    public var description: String {
        [role.map { "role=\($0)" }, label.map { "label=\($0)" }, id.map { "id=\($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    @MainActor
    fileprivate func matches(_ view: NSView) -> Bool {
        // On macOS a cell-backed NSControl often reports AXUnknown: its AX element
        // is the cell. Return the NSView that actually receives the input.
        let viewRole = view.accessibilityRole()
        let nativeRole = viewRole == nil || viewRole == .unknown
            ? (view as? NSControl)?.cell?.accessibilityRole() ?? viewRole : viewRole
        if let role, nativeRole?.rawValue != role { return false }
        if let id, view.accessibilityIdentifier() != id && view.identifier?.rawValue != id { return false }
        guard let label else { return true }
        if let name = view.accessibilityLabel(), !name.isEmpty { return name == label }
        if let title = view.accessibilityTitle(), !title.isEmpty { return title == label }
        if let button = view as? NSButton { return button.title == label }
        // Static text often provides its accessible name as its value. Never use editable values.
        if nativeRole == .staticText, let field = view as? NSTextField { return field.stringValue == label }
        return false
    }
}

private struct DriverError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// In-process interaction with a mounted NSView subtree. This module installs no JS globals,
/// opens no sockets, and neither reads nor dispatches Effect model messages.
@MainActor
public final class NativeTestDriver {
    private let root: NSView

    public init(root: NSView) { self.root = root }

    private func match(_ locator: NativeLocator) throws -> NSView? {
        guard root.window != nil else { throw DriverError("The test root is not attached to a window") }
        guard locator.role != nil || locator.label != nil || locator.id != nil else {
            throw DriverError("Provide at least one of role, label or id")
        }
        var found: NSView?
        func visit(_ view: NSView) throws {
            guard !view.isHidden else { return }
            if locator.matches(view) {
                guard found == nil else { throw DriverError("Ambiguous native locator: \(locator)") }
                found = view
            }
            for child in view.subviews { try visit(child) }
        }
        if !root.isHiddenOrHasHiddenAncestor { try visit(root) }
        return found
    }

    /// Resolves afresh on each call; hidden subtrees are skipped. Zero and multiple matches fail.
    public func find(_ locator: NativeLocator) throws -> NSView {
        guard let view = try match(locator) else { throw DriverError("No native match: \(locator)") }
        return view
    }

    /// Yields the main actor between attempts so JavaScriptCore, AppKit and the renderer can run.
    @discardableResult
    public func waitFor(_ locator: NativeLocator, focused: Bool = false, timeout: Duration = .seconds(2)) async throws -> NSView {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while true {
            try Task.checkCancellation()
            if let view = try match(locator), !focused || hasFocus(view) { return view }
            guard clock.now < deadline else {
                throw DriverError("Timed out waiting for \(focused ? "focused " : "")native match: \(locator)")
            }
            try await clock.sleep(until: min(deadline, clock.now + .milliseconds(10)))
        }
    }

    /// Invokes AppKit's native button click, including checkbox state changes and target/action.
    public func press(_ locator: NativeLocator) throws {
        guard let button = try find(locator) as? NSButton, button.isEnabled else {
            throw DriverError("Expected an enabled NSButton: \(locator)")
        }
        button.performClick(nil)
    }

    private func hasFocus(_ view: NSView) -> Bool {
        guard let responder = view.window?.firstResponder else { return false }
        return responder === view || (view as? NSControl)?.currentEditor() === responder
    }

    public func isFocused(_ locator: NativeLocator) throws -> Bool { hasFocus(try find(locator)) }

    private func focus(_ view: NSView, locator: NativeLocator) throws {
        if hasFocus(view) { return }
        guard view.window?.makeFirstResponder(view) == true, hasFocus(view) else {
            throw DriverError("AppKit declined focus: \(locator)")
        }
    }

    public func focus(_ locator: NativeLocator) throws { try focus(find(locator), locator: locator) }

    /// Commits text via the actual first responder (including AppKit's shared field editor), at
    /// the current selection. This is native text insertion, not a synthesized IME or hardware key.
    public func insertText(_ text: String, into locator: NativeLocator) throws {
        let view = try find(locator)
        if let field = view as? NSTextField, !field.isEditable || !field.isEnabled {
            throw DriverError("Text field is not editable: \(locator)")
        }
        try focus(view, locator: locator)
        guard let client = view.window?.firstResponder as? NSTextInputClient,
              (client as? NSTextView)?.isEditable != false else {
            throw DriverError("Expected an editable text input client: \(locator)")
        }
        client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// AppKit window-base coordinates in points, including all ancestor transforms.
    public func frameInWindow(of locator: NativeLocator) throws -> NSRect {
        let view = try find(locator)
        root.window?.contentView?.layoutSubtreeIfNeeded()
        return view.convert(view.bounds, to: nil)
    }

    /// Captures native NSView drawing only, not the desktop, window chrome, or other windows.
    public func screenshotPNG(of locator: NativeLocator? = nil) throws -> Data {
        let view = try locator.map(find) ?? root
        guard let window = view.window else { throw DriverError("Screenshot requires an attached view") }
        window.contentView?.layoutSubtreeIfNeeded()
        guard !view.isHiddenOrHasHiddenAncestor, !view.bounds.isEmpty,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw DriverError("View is hidden or has no drawable area")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw DriverError("Cannot encode PNG") }
        return data
    }

    /// Runs the UTF-8 JSON emitted by `nativeFixture` in `effect-appkit/testing`. This is a closed
    /// list of native operations on the supplied subtree, not script evaluation or a network API.
    public func runFixture(_ data: Data, timeout: Duration = .seconds(2)) async throws {
        struct Step: Decodable {
            enum Action: String, Decodable { case expect, expectFocused, press, focus, insertText }
            let action: Action
            let target: NativeLocator
            let text: String?
        }
        for (index, step) in try JSONDecoder().decode([Step].self, from: data).enumerated() {
            do {
                try Task.checkCancellation()
                switch step.action {
                case .expect, .expectFocused:
                    try await waitFor(step.target, focused: step.action == .expectFocused, timeout: timeout)
                case .press: try press(step.target)
                case .focus: try focus(step.target)
                case .insertText:
                    guard let text = step.text else { throw DriverError("insertText needs a text string") }
                    try insertText(text, into: step.target)
                }
            } catch is CancellationError { throw CancellationError() }
            catch { throw DriverError("Native fixture step \(index + 1) (\(step.action.rawValue)): \(error.localizedDescription)") }
        }
    }
}
