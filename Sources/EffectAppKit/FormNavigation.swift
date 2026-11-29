import AppKit

@MainActor
final class FormNavigation: NSObject {
    var focusChange: ((NSView, Bool) -> Void)?
    // A presentation is owned through both its live content window and its anchor.
    private struct Region {
        weak var root: NSView?
        weak var window: NSWindow?
        weak var anchor: NSView?
        let observation: NSKeyValueObservation
    }
    private var regions: [Region] = []
    private weak var focused: NSView?
    private let watched = NSHashTable<NSView>.weakObjects()
    private let ranks = NSMapTable<NSView, NSNumber>.weakToStrongObjects()
    private var queued = false
    private var orderDirty = false

    private struct Edge {
        weak var from: NSView?
        weak var original: NSView?
        weak var replacement: NSView?
        weak var window: NSWindow?
    }
    private var changed: [Edge] = []

    func attach(_ surface: EffectAppKitView?) {
        let window = surface?.window
        if regions.first?.window !== window, let previous = focused {
            focused = nil
            focusChange?(previous, false)
        }
        restoreEdges()
        regions.removeAll()
        NotificationCenter.default.removeObserver(self)
        if let surface, let window {
            addRegion(surface, in: window, anchor: nil)
            for name in [NSWindow.didUpdateNotification, NSWindow.didBecomeKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)), name: name, object: nil)
            }
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged(_:)), name: NSTextView.didChangeSelectionNotification, object: nil)
        }
        invalidateOrder()
        schedule()
    }

    private func addRegion(_ root: NSView, in window: NSWindow, anchor: NSView?) {
        let observation = window.observe(\.firstResponder) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
        regions.append(Region(root: root, window: window, anchor: anchor, observation: observation))
    }

    func present(_ root: NSView, from anchor: NSView) {
        guard windowOwning(anchor) != nil, let window = root.window else { return }
        addRegion(root, in: window, anchor: anchor)
        invalidateOrder()
        schedule()
    }

    func dismiss(_ root: NSView) {
        regions.removeAll { $0.root === root }
        invalidateOrder()
        schedule()
    }

    func windowOwning(_ view: NSView) -> NSWindow? {
        var current = view
        for region in regions.reversed() {
            guard let root = region.root, let window = region.window, current.window === window,
                  root.window === window, current === root || current.isDescendant(of: root) else { continue }
            if root === regions.first?.root { return view.window }
            guard let anchor = region.anchor else { return nil }
            current = anchor
        }
        return nil
    }

    @objc private func windowChanged(_ note: Notification) {
        if let window = note.object as? NSWindow, regions.contains(where: { $0.window === window }) { schedule() }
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
        guard let text = note.object as? NSTextView, let window = text.window else { return }
        let input = (text.delegate as? NSTextField)?.delegate as? FormInput ?? text.delegate as? FormInput
        if let input, windowOwning(input.view) === window { input.selectionChanged(in: text) }
    }

    @objc private func refresh() {
        if orderDirty || changed.contains(where: { $0.from?.nextKeyView !== $0.replacement }) {
            orderDirty = false
            restoreEdges()
            for region in regions {
                if let window = region.window, let root = region.root, windowOwning(root) === window { order(window, root: root) }
            }
        }
        guard let window = (regions.last(where: { $0.window?.isKeyWindow == true }) ?? regions.last)?.window else { return }
        let responder = window.firstResponder as? NSView
        let owner: NSView?
        if let editor = responder as? NSTextView, editor.isFieldEditor {
            let field = editor.delegate as? NSTextField
            if let field, windowOwning(field) === window { (field.delegate as? FormInput)?.applyRequestedSelection() }
            owner = field
        } else { owner = responder }
        let next = owner.flatMap { watched.contains($0) && windowOwning($0) === window ? $0 : nil }
        guard next !== focused else { return }
        let previous = focused
        focused = next
        if let previous { focusChange?(previous, false) }
        if let next { focusChange?(next, true) }
    }

    private func restoreEdges() {
        let active = changed.filter {
            guard let window = $0.window, let from = $0.from, from.window === window,
                  let original = $0.original, original.window === window else { return false }
            return from.nextKeyView === $0.replacement
        }
        changed.removeAll(keepingCapacity: true)
        for edge in active { edge.from?.nextKeyView = edge.original }
    }

    // Reorder only explicitly ranked slots in the native key loop. The window's
    // other controls keep their slots, including those outside the JS surface.
    private func order(_ window: NSWindow, root: NSView) {
        guard ranks.count > 1, let first = window.contentView else { return }
        if first.nextKeyView == nil { window.recalculateKeyViewLoop() }
        // Preserve each ranked control together with its private AppKit accessory
        // views. Only edges between segments need changing; leave their interiors alone.
        typealias Segment = (first: NSView, last: NSView, rank: Int?)
        var segments = [Segment](), seen = Set<ObjectIdentifier>(), cursor: NSView? = first
        while let view = cursor, seen.insert(ObjectIdentifier(view)).inserted {
            let rank = view.isDescendant(of: root) ? ranks.object(forKey: view)?.intValue : nil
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
        let firstChange = changed.count
        for i in segments.indices {
            let from = segments[i].last, to = segments[(i + 1) % segments.count].first
            if from.nextKeyView !== to { changed.append(Edge(from: from, original: from.nextKeyView, replacement: to, window: window)) }
        }
        for edge in changed[firstChange...] { edge.from?.nextKeyView = edge.replacement }
    }
}
