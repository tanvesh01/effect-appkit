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
            case "label" where SingleLineFields.kinds.contains(node.kind):
                return (node.fieldAccessibilityLabel.isEmpty ? node.placeholder : node.fieldAccessibilityLabel) == query
            case "label" where node.kind == "slider" || node.kind == "textEditor" || node.kind == "symbolImage":
                return node.controlLabel == query
            case "label", "text":
                switch node.kind {
                case "button" where !node.children.isEmpty: return key == "label" && node.controlLabel == query
                case "button", "checkbox", "stepper", "progress", "gauge", "symbolLabel", "groupBox", "disclosureGroup", "section", "text", "label", "markdown": return node.text == query
                case "sectionWithFooter": return node.text == query || node.footerText == query
                case "labeledContent": return node.text == query || node.contentValue == query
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
        if let hit = regions.first(where: { $0.visibleBounds(in: geometry).contains(point) }) { select(hit.node) }
    }

    fileprivate func select(_ hit: NativeNode) {
        guard isPicking, hit.isInside(root) else { return }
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
        case "row", "stack", "zStack", "grid", "gridRow", "scroll", "list", "form", "groupBox", "untitledGroupBox", "disclosureGroup", "section", "sectionWithFooter", "button": return children.allSatisfy(\.isHistoryDrawing)
        case "checkbox", "slider", "stepper", "label", "progress", "gauge", "labeledContent", "symbolLabel", "symbolImage", "text",
             "assetImage", "rectangle", "roundedRectangle", "capsule", "circle", "ellipse", "spacer", "divider", "markdown": return true
        default: return false
        }
    }
}

struct PickRegion {
    let node: NativeNode
    let bounds: Anchor<CGRect>
    var siblingZIndex: Double
    var viewports: [Anchor<CGRect>] = []

    func visibleBounds(in geometry: GeometryProxy) -> CGRect {
        viewports.reduce(geometry[bounds]) { $0.intersection(geometry[$1]) }
    }
}

struct PickRegions: PreferenceKey {
    static var defaultValue: [PickRegion] { [] }
    static func reduce(value: inout [PickRegion], nextValue: () -> [PickRegion]) {
        value.append(contentsOf: nextValue())
    }

    // Rank the deepest target in the frontmost subtree first, for both tap and simulator hover.
    @MainActor static func frontToBack(_ regions: [PickRegion]) -> [PickRegion] {
        var ordered: [PickRegion] = [], ancestors: [PickRegion] = []
        for region in regions.reversed() {
            while let parent = ancestors.last, !region.node.isInside(parent.node) {
                ordered.append(ancestors.removeLast())
            }
            ancestors.append(region)
        }
        ordered.append(contentsOf: ancestors.reversed())
        return ordered
    }
}

extension View {
    // An offscreen row can still be mounted. Do not let it cover neighboring controls in the picker.
    func clipInspectionTargets() -> some View {
        transformAnchorPreference(key: PickRegions.self, value: .bounds) { regions, viewport in
            for i in regions.indices { regions[i].viewports.append(viewport) }
        }
    }
}

#if targetEnvironment(simulator)
private struct SimulatorPickTargets: View {
    let targets: [PickRegion]
    let geometry: GeometryProxy
    let inspector: NativeInspector
    @State private var hovered: NativeNode?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(targets.indices, id: \.self) { rank in
                let region = targets[rank]
                let rect = region.visibleBounds(in: geometry)
                if !rect.isEmpty {
                    Rectangle()
                        .fill(.clear)
                        .overlay {
                            if hovered === region.node { Rectangle().strokeBorder(.tint, lineWidth: 2) }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: region.node.kind))
                        .accessibilityIdentifier("EffectSwiftUI.hoverTarget.\(rank)")
                        .accessibilityAction(named: Text(verbatim: "Inspect Effect owner")) {
                            hovered = region.node
                            inspector.select(region.node)
                        }
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("EffectSwiftUI.hoverSurface")
    }
}
#endif

struct InspectionTarget: ViewModifier {
    let node: NativeNode
    let inspector: NativeInspector

    func body(content: Content) -> some View {
        let picking = inspector.isPicking
        let zIndex = picking ? node.style?.zIndex ?? 0 : 0
        let ordersChildren = node.registration == nil
        return content
            .onAppear { inspector.appeared(node) }
            .onDisappear { inspector.disappeared(node) }
            .transformAnchorPreference(key: PickRegions.self, value: .bounds) { regions, bounds in
                guard picking else { return }
                // Stable sort: equal layers retain SwiftUI's sibling order. A descendant's index competes
                // only with its siblings, so pass the whole finished subtree up at this node's index.
                let hasLayers = regions.contains { $0.siblingZIndex != 0 }
                if hasLayers && ordersChildren { regions.sort { $0.siblingZIndex < $1.siblingZIndex } }
                if hasLayers || zIndex != 0 {
                    for i in regions.indices { regions[i].siblingZIndex = zIndex }
                }
                regions.append(PickRegion(node: node, bounds: bounds, siblingZIndex: zIndex))
            }
    }
}

struct DevToolsSurface: View {
    let root: NativeNode
    let inspector: NativeInspector

    var body: some View {
        VStack(spacing: 0) {
            switch inspector.mode {
            case .preview(_, let seq):
                HStack {
                    Text("History #\(seq)")
                    Button("Resume live view", action: inspector.resume)
                }
            case .picking:
                Button("Cancel pick", action: inspector.togglePicking)
            case .live:
                EmptyView()
            }
            inspectedContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contextMenu {
            if inspector.canPick, case .live = inspector.mode {
                Button("Pick a control", action: inspector.togglePicking)
            }
        }
    }

    private var inspectedContent: some View {
        ZStack {
            NodeView(node: root)
                .environment(inspector)
                .disabled(inspector.blocksInput)
                .allowsHitTesting(!inspector.blocksInput)
                .accessibilityHidden(inspector.blocksInput)
                .opacity(inspector.isPreviewing ? 0 : 1)
                .overlayPreferenceValue(PickRegions.self) { regions in
                    if inspector.isPicking {
                        let targets = PickRegions.frontToBack(regions)
                        GeometryReader { geometry in
                            ZStack {
                                Color.clear
                                #if targetEnvironment(simulator)
                                SimulatorPickTargets(targets: targets, geometry: geometry, inspector: inspector)
                                #endif
                            }
                                .contentShape(Rectangle())
                                .onTapGesture(coordinateSpace: .local) { point in
                                    inspector.pick(in: targets, at: point, geometry: geometry)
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
