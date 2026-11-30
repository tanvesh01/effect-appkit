#if DEBUG
import JavaScriptCore
import SwiftUI

@MainActor @Observable
final class NativeInspector {
    enum Mode {
        case live, picking
        case preview(NativeNode, seq: Int)
    }

    private(set) var mode = Mode.live
    var isPicking: Bool { if case .picking = mode { return true }; return false }
    var isPreviewing: Bool { if case .preview = mode { return true }; return false }
    var blocksInput: Bool { if case .live = mode { return false }; return true }
    var canPick: Bool { onPick != nil }

    private let root: NativeNode
    @ObservationIgnored private var visible: [ObjectIdentifier: Int] = [:]
    private var onPick: JSValue?
    @ObservationIgnored private var onResume: JSValue?

    init(root: NativeNode) { self.root = root }

    func install(_ bind: (String, Any) -> Void) {
        bind("__suDevToolsMatch", { [weak self] (value: JSValue, key: String, query: String) -> Bool in
            guard let self, let node = value.toObject() as? NativeNode,
                  self.visible[ObjectIdentifier(node)] != nil, node.isInside(self.root) else { return false }
            switch key {
            case "tag": return query == "*" || query == node.kind
            case "id": return !query.isEmpty && node.accessibilityIdentifier == query
            case "label" where node.kind == "slider": return node.controlLabel == query
            case "label", "text":
                switch node.kind {
                case "button", "checkbox", "text", "label": return node.text == query
                default: return false
                }
            default: return false
            }
        } as @convention(block) (JSValue, String, String) -> Bool)
        bind("__suDevToolsPreview", { [weak self] (value: JSValue, seq: Int) -> Bool in
            guard let self else { return false }
            if value.isNull { self.mode = .live; return true }
            guard self.visible[ObjectIdentifier(self.root)] != nil,
                  let drawing = value.toObject() as? NativeNode, drawing.parent == nil,
                  drawing !== self.root, drawing.isHistoryDrawing else { return false }
            self.mode = .preview(drawing, seq: seq)
            return true
        } as @convention(block) (JSValue, Int) -> Bool)
        bind("__suDevToolsObserve", { [weak self] (pick: JSValue, resume: JSValue) in
            self?.mode = .live
            self?.onPick = pick.isNull || pick.isUndefined ? nil : pick
            self?.onResume = resume.isNull || resume.isUndefined ? nil : resume
        } as @convention(block) (JSValue, JSValue) -> Void)
    }

    func appeared(_ node: NativeNode) { visible[ObjectIdentifier(node), default: 0] += 1 }

    func disappeared(_ node: NativeNode) {
        let key = ObjectIdentifier(node)
        if let count = visible[key], count > 1 { visible[key] = count - 1 }
        else { visible.removeValue(forKey: key) }
    }

    func togglePicking() { mode = isPicking ? .live : .picking }

    fileprivate func pick(in regions: [PickRegion], at point: CGPoint, geometry: GeometryProxy) {
        guard isPicking else { return }
        defer { mode = .live }
        var hit: NativeNode?
        // SwiftUI reduces siblings in paint order. Prefer the frontmost subtree, then its deepest hit.
        for region in regions.reversed() where geometry[region.bounds].contains(point) {
            if let hit, !region.node.isInside(hit) { continue }
            hit = region.node
        }
        guard let hit, hit.isInside(root) else { return }
        let contains: @convention(block) (JSValue) -> Bool = { [weak hit] candidate in
            guard let node = candidate.toObject() as? NativeNode else { return false }
            return hit?.isInside(node) == true
        }
        onPick?.call(withArguments: [contains])
    }

    func resume() { onResume?.call(withArguments: []) }

    func close() {
        mode = .live
        onPick = nil
        onResume = nil
        visible.removeAll()
    }
}

private extension NativeNode {
    func isInside(_ ancestor: NativeNode) -> Bool {
        var node: NativeNode? = self
        while let current = node {
            if current === ancestor { return true }
            node = current.parent
        }
        return false
    }

    // Never run a registered view builder or mount a second copy of a live control for history.
    var isHistoryDrawing: Bool {
        switch kind {
        case "row", "stack": return children.allSatisfy(\.isHistoryDrawing)
        case "button", "checkbox", "slider", "label", "text": return true
        default: return false
        }
    }
}

private struct PickRegion {
    let node: NativeNode
    let bounds: Anchor<CGRect>
}

private struct PickRegions: PreferenceKey {
    static var defaultValue: [PickRegion] { [] }
    static func reduce(value: inout [PickRegion], nextValue: () -> [PickRegion]) {
        value.append(contentsOf: nextValue())
    }
}

struct InspectionTarget: ViewModifier {
    let node: NativeNode
    let inspector: NativeInspector

    func body(content: Content) -> some View {
        let picking = inspector.isPicking
        return content
            .onAppear { inspector.appeared(node) }
            .onDisappear { inspector.disappeared(node) }
            .transformAnchorPreference(key: PickRegions.self, value: .bounds) { regions, bounds in
                if picking { regions.append(PickRegion(node: node, bounds: bounds)) }
            }
    }
}

struct DevToolsSurface: View {
    let root: NativeNode
    let tools: SwiftUIDevTools
    let inspector: NativeInspector?
    @State private var showsViewer = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Open DevTools") { showsViewer = true }
                if let inspector { inspectorControls(inspector) }
            }
            Group {
                if let inspector { inspectedContent(inspector) }
                else { NodeView(node: root) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $showsViewer) { DevToolsViewer(url: tools.viewerURL) }
    }

    @ViewBuilder private func inspectorControls(_ inspector: NativeInspector) -> some View {
        switch inspector.mode {
        case .preview(_, let seq):
            Text("History #\(seq)")
            Button("Resume live view", action: inspector.resume)
        case .live, .picking:
            if inspector.canPick {
                Button(inspector.isPicking ? "Cancel pick" : "Pick a control", action: inspector.togglePicking)
            }
        }
    }

    private func inspectedContent(_ inspector: NativeInspector) -> some View {
        ZStack {
            NodeView(node: root)
                .environment(inspector)
                .disabled(inspector.blocksInput)
                .allowsHitTesting(!inspector.blocksInput)
                .accessibilityHidden(inspector.blocksInput)
                .opacity(inspector.isPreviewing ? 0 : 1)
                .overlayPreferenceValue(PickRegions.self) { regions in
                    if inspector.isPicking {
                        GeometryReader { geometry in
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture(coordinateSpace: .local) { point in
                                    inspector.pick(in: regions, at: point, geometry: geometry)
                                }
                        }
                    }
                }
            if case .preview(let drawing, _) = inspector.mode {
                NodeView(node: drawing)
                    .disabled(true)
                    .allowsHitTesting(false)
            }
        }
    }
}
#endif
