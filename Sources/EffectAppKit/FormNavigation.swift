import AppKit

@MainActor
final class FormNavigation: NSObject {
    var focusChange: ((NSView, Bool) -> Void)?
    private weak var window: NSWindow?
    private weak var surface: EffectAppKitView?
    private weak var focused: NSView?
    private let watched = NSHashTable<NSView>.weakObjects()
    private let ranks = NSMapTable<NSView, NSNumber>.weakToStrongObjects()
    private var observation: NSKeyValueObservation?
    private var queued = false
    private var orderDirty = false

    private struct Edge {
        weak var from: NSView?
        weak var original: NSView?
        weak var replacement: NSView?
    }
    private var changed: [Edge] = []

    func attach(_ surface: EffectAppKitView?) {
        let window = surface?.window
        self.surface = surface
        if self.window !== window, let previous = focused {
            focused = nil
            focusChange?(previous, false)
        }
        restoreEdges()
        observation = nil
        NotificationCenter.default.removeObserver(self)
        self.window = window
        if let window {
            observation = window.observe(\.firstResponder) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.schedule() }
            }
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSWindow.didUpdateNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged(_:)), name: NSTextView.didChangeSelectionNotification, object: nil)
        }
        invalidateOrder()
        schedule()
    }

    func watch(_ view: NSView, _ enabled: Bool) {
        if enabled { watched.add(view); schedule() } else { watched.remove(view); if focused === view { focused = nil } }
    }

    func rank(_ view: NSView, _ value: Int?) {
        if let value { ranks.setObject(NSNumber(value: value), forKey: view) } else { ranks.removeObject(forKey: view) }
        orderDirty = true
        schedule()
    }

    func invalidateOrder() {
        if ranks.count != 0 || !changed.isEmpty { orderDirty = true; schedule() }
    }

    func schedule() {
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in self?.queued = false; self?.refresh() }
    }

    @objc private func selectionChanged(_ note: Notification) {
        guard let text = note.object as? NSTextView, text.window === window, let surface else { return }
        let input = (text.delegate as? NSTextField)?.delegate as? FormInput ?? text.delegate as? FormInput
        if let input, input.view.isDescendant(of: surface) { input.selectionChanged(in: text) }
    }

    @objc private func refresh() {
        if let window, orderDirty || changed.contains(where: { $0.from?.nextKeyView !== $0.replacement }) {
            orderDirty = false
            order(window)
        }
        guard let window else { return }
        let responder = window.firstResponder as? NSView
        let owner: NSView?
        if let editor = responder as? NSTextView, editor.isFieldEditor {
            let field = editor.delegate as? NSTextField
            if let field, let surface, field.isDescendant(of: surface) { (field.delegate as? FormInput)?.applyRequestedSelection() }
            owner = field
        } else { owner = responder }
        let next = owner.flatMap { watched.contains($0) ? $0 : nil }
        guard next !== focused else { return }
        let previous = focused
        focused = next
        if let previous { focusChange?(previous, false) }
        if let next { focusChange?(next, true) }
    }

    private func restoreEdges() {
        let active = changed.filter { $0.from?.nextKeyView === $0.replacement }
        changed.removeAll(keepingCapacity: true)
        for edge in active { edge.from?.nextKeyView = edge.original }
    }

    // Reorder only explicitly ranked slots in the native key loop. The window's
    // other controls keep their slots, including those outside the JS surface.
    private func order(_ window: NSWindow) {
        restoreEdges()
        guard ranks.count > 1, let first = window.contentView else { return }
        if first.nextKeyView == nil { window.recalculateKeyViewLoop() }
        // Preserve each ranked control together with its private AppKit accessory
        // views. Only edges between segments need changing; leave their interiors alone.
        typealias Segment = (first: NSView, last: NSView, rank: Int?)
        var segments = [Segment](), seen = Set<ObjectIdentifier>(), cursor: NSView? = first
        while let view = cursor, seen.insert(ObjectIdentifier(view)).inserted {
            let rank = ranks.object(forKey: view)?.intValue
            if rank == nil, let i = segments.indices.last,
               segments[i].rank == nil || view.isDescendant(of: segments[i].first) {
                segments[i].last = view
            } else {
                segments.append((view, view, rank))
            }
            cursor = view.nextKeyView
        }
        guard cursor === first else { return }
        let ranked = segments.filter { $0.rank != nil }.sorted { $0.rank! < $1.rank! }
        var index = 0
        for i in segments.indices where segments[i].rank != nil {
            segments[i] = ranked[index]
            index += 1
        }
        for i in segments.indices {
            let from = segments[i].last, to = segments[(i + 1) % segments.count].first
            if from.nextKeyView !== to { changed.append(Edge(from: from, original: from.nextKeyView, replacement: to)) }
        }
        for edge in changed { edge.from?.nextKeyView = edge.replacement }
    }
}
