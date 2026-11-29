import AppKit

struct WorkspaceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor protocol WorkspaceProperties: NSView {
    /// A null JSON value removes the property. Return false for unknown keys.
    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool
}
@MainActor protocol WorkspaceContainer: NSView {
    func insertWorkspaceChild(_ view: NSView, before: NSView?) throws
    func removeWorkspaceChild(_ view: NSView)
}
@MainActor protocol WorkspaceEventSource: NSView { var emit: ((String, Any) -> Void)? { get set } }

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T? {
    try JSONDecoder().decode(T?.self, from: Data(json.utf8))
}

// NSStackView aligns edges/centers, not sizes: .width is not a fill mode.
// Choosing fill explicitly constrains each arranged child's cross-axis size.
@MainActor class WorkspaceStack: NSStackView {
    private var fills: [NSView: NSLayoutConstraint] = [:]
    var fillCrossAxis = false {
        didSet {
            guard fillCrossAxis != oldValue else { return }
            if fillCrossAxis { for child in arrangedSubviews { constrain(child) } }
            else { for constraint in fills.values { constraint.isActive = false }; fills.removeAll() }
        }
    }
    override var edgeInsets: NSEdgeInsets {
        didSet { for constraint in fills.values { constraint.constant = crossInset } }
    }
    private var crossInset: CGFloat {
        orientation == .vertical ? -edgeInsets.left - edgeInsets.right : -edgeInsets.top - edgeInsets.bottom
    }
    private func constrain(_ view: NSView) {
        guard fillCrossAxis, fills[view] == nil else { return }
        let constraint = orientation == .vertical ? view.widthAnchor.constraint(equalTo: widthAnchor, constant: crossInset)
            : view.heightAnchor.constraint(equalTo: heightAnchor, constant: crossInset)
        constraint.priority = NSLayoutConstraint.Priority(999) // An explicit child size wins.
        constraint.isActive = true; fills[view] = constraint
    }
    override func addArrangedSubview(_ view: NSView) { super.addArrangedSubview(view); constrain(view) }
    override func insertArrangedSubview(_ view: NSView, at index: Int) { super.insertArrangedSubview(view, at: index); constrain(view) }
    override func willRemoveSubview(_ subview: NSView) {
        fills.removeValue(forKey: subview)?.isActive = false
        super.willRemoveSubview(subview)
    }
}

@MainActor enum WorkspaceLayout {
    static func make(_ kind: String) -> NSView? {
        switch kind {
        case "grid": return WorkspaceGrid()
        case "split": let split = WorkspaceSplit(); split.isVertical = true; split.dividerStyle = .thin; return split
        case "scroll": return WorkspaceScroll()
        case "material": return WorkspaceMaterial()
        case "glass": return WorkspaceGlass()
        case "image": return WorkspaceImage()
        case "inputArea": return WorkspaceInputArea()
        case "list", "table", "outline": return WorkspaceCollection(kind: kind)
        case "desktop", "navigation", "menuButton", "popover", "sheet", "alert": return WorkspaceChrome(kind: kind)
        default: return nil
        }
    }

    static func pin(_ content: NSView, to parent: NSView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(content)
        NSLayoutConstraint.activate([content.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
                                     content.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
                                     content.topAnchor.constraint(equalTo: parent.topAnchor),
                                     content.bottomAnchor.constraint(equalTo: parent.bottomAnchor)])
    }

    static func insert(_ view: NSView, into parent: NSView, before: NSView?) throws {
        if let container = parent as? WorkspaceContainer { try container.insertWorkspaceChild(view, before: before); return }
        guard let stack = parent as? NSStackView else { throw WorkspaceError("AppKit: this view does not accept children") }
        if let before {
            guard let index = stack.arrangedSubviews.firstIndex(of: before) else { throw WorkspaceError("Invalid stack insertion reference") }
            stack.insertArrangedSubview(view, at: index)
        } else { stack.addArrangedSubview(view) }
    }

    private struct Size: Decodable { let width, height, minWidth, minHeight: CGFloat? }
    private struct Style: Decodable {
        enum Font: String, Decodable { case body, headline, title, caption, monospaced, display, eyebrow }
        enum Color: String, Decodable { case label, secondary, accent, red }
        let font: Font?; let color: Color?; let wrap: Bool?
    }
    enum Alignment: String, Decodable { case leading, center, trailing, fill }

    static func size(_ json: String, view: NSView, replacing previous: inout [NSLayoutConstraint]) throws {
        let size = try decode(Size.self, json)
        var next: [NSLayoutConstraint] = []
        if let size {
            guard (size.width ?? .infinity) >= (size.minWidth ?? 0), (size.height ?? .infinity) >= (size.minHeight ?? 0) else {
                throw WorkspaceError("Minimum size exceeds requested size")
            }
            for (value, axis, minimum) in [(size.width, view.widthAnchor, false), (size.height, view.heightAnchor, false),
                                           (size.minWidth, view.widthAnchor, true), (size.minHeight, view.heightAnchor, true)] {
                guard let value else { continue }
                guard value.isFinite, value >= 0 else { throw WorkspaceError("Sizes must be finite, nonnegative points") }
                next.append(minimum ? axis.constraint(greaterThanOrEqualToConstant: value) : axis.constraint(equalToConstant: value))
            }
        }
        NSLayoutConstraint.deactivate(previous)
        previous = next
        NSLayoutConstraint.activate(next)
    }

    static func set(_ key: String, json: String, view: NSView) throws -> Bool {
        if let props = view as? WorkspaceProperties, try props.setWorkspaceProperty(key, json: json) { return true }
        if key == "controlStyle", let shell = view as? ControlGlass {
            try shell.apply(json)
            return true
        }
        if let stack = view as? WorkspaceStack {
            switch key {
            case "spacing", "padding":
                let n = try decode(CGFloat.self, json) ?? (key == "spacing" ? 8 : 0)
                guard n.isFinite, n >= 0 else { throw WorkspaceError("Stack spacing and padding must be nonnegative points") }
                if key == "spacing" { stack.spacing = n } else { stack.edgeInsets = NSEdgeInsets(top: n, left: n, bottom: n, right: n) }
                return true
            case "alignment":
                let horizontal = stack.orientation == .horizontal
                let alignment = try decode(Alignment.self, json) ?? (horizontal ? .center : .leading)
                stack.fillCrossAxis = alignment == .fill
                switch alignment {
                case .leading: stack.alignment = horizontal ? .top : .leading
                case .center: stack.alignment = horizontal ? .centerY : .centerX
                case .trailing: stack.alignment = horizontal ? .bottom : .trailing
                case .fill: stack.alignment = horizontal ? .top : .leading
                }
                return true
            default: break
            }
        }
        if key == "textStyle", let label = view as? NSTextField {
            let style = try decode(Style.self, json)
            label.usesSingleLineMode = style?.wrap != true
            label.cell?.wraps = style?.wrap == true
            label.cell?.isScrollable = style?.wrap != true
            label.setContentCompressionResistancePriority(style?.wrap == true ? .defaultLow : .defaultHigh, for: .horizontal)
            label.lineBreakMode = style?.wrap == true ? .byWordWrapping : .byTruncatingTail
            label.maximumNumberOfLines = style?.wrap == true ? 0 : 1
            switch style?.font ?? .body {
            case .body: label.font = .preferredFont(forTextStyle: .body)
            case .headline: label.font = .preferredFont(forTextStyle: .headline)
            case .title: label.font = .preferredFont(forTextStyle: .title1)
            case .caption: label.font = .preferredFont(forTextStyle: .caption1)
            case .monospaced: label.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            case .display:
                let base = NSFont.systemFont(ofSize: 48, weight: .semibold)
                label.font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 48) } ?? base
            case .eyebrow: label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            }
            switch style?.color ?? .label {
            case .label: label.textColor = .labelColor
            case .secondary: label.textColor = .secondaryLabelColor
            case .accent: label.textColor = .controlAccentColor
            case .red: label.textColor = .systemRed
            }
            return true
        }
        return false
    }
}

@MainActor private final class WorkspaceSplit: NSSplitView, WorkspaceContainer, WorkspaceProperties {
    func insertWorkspaceChild(_ view: NSView, before: NSView?) throws {
        if let before {
            guard let i = arrangedSubviews.firstIndex(of: before) else { throw WorkspaceError("Invalid split insertion reference") }
            insertArrangedSubview(view, at: i)
        } else { addArrangedSubview(view) }
    }
    func removeWorkspaceChild(_ view: NSView) { removeArrangedSubview(view); view.removeFromSuperview() }
    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        guard key == "axis" else { return false }
        switch try decode(String.self, json) ?? "horizontal" {
        case "horizontal": isVertical = true
        case "vertical": isVertical = false
        default: throw WorkspaceError("Unknown split axis")
        }
        return true
    }
}

@MainActor private final class WorkspaceGrid: NSView, WorkspaceProperties, WorkspaceContainer {
    private let grid = NSGridView()
    private var children: [NSView] = []
    private var columns = 2
    private var dirty = false
    override init(frame: NSRect) { super.init(frame: frame); WorkspaceLayout.pin(grid, to: self) }
    required init?(coder: NSCoder) { nil }
    private func invalidate() { dirty = true; needsUpdateConstraints = true }
    func insertWorkspaceChild(_ view: NSView, before: NSView?) throws {
        if let before {
            guard let i = children.firstIndex(of: before) else { throw WorkspaceError("Invalid grid insertion reference") }
            children.insert(view, at: i)
        } else { children.append(view) }
        invalidate()
    }
    func removeWorkspaceChild(_ view: NSView) {
        if let i = children.firstIndex(of: view) { children.remove(at: i) }
        grid.cell(for: view)?.contentView = nil
        view.removeFromSuperview(); invalidate()
    }
    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        switch key {
        case "columns":
            let n = try decode(Int.self, json) ?? 2
            guard n > 0 else { throw WorkspaceError("Grid columns must be positive") }
            if columns != n { columns = n; invalidate() }
        case "spacing":
            let n = try decode(CGFloat.self, json) ?? 8
            guard n >= 0 else { throw WorkspaceError("Grid spacing must be nonnegative") }
            grid.columnSpacing = n; grid.rowSpacing = n
        default: return false
        }
        return true
    }
    override func updateConstraints() {
        if dirty {
            dirty = false
            let n = min(columns, children.count)
            let rows = n > 0 ? 1 + (children.count - 1) / n : 0
            while grid.numberOfRows > rows { grid.removeRow(at: grid.numberOfRows - 1) }
            while grid.numberOfColumns > n { grid.removeColumn(at: grid.numberOfColumns - 1) }
            while grid.numberOfColumns < n { grid.addColumn(with: []) }
            while grid.numberOfRows < rows { grid.addRow(with: []) }
            for i in 0..<(n * rows) {
                let cell = grid.cell(atColumnIndex: i % n, rowIndex: i / n)
                let child = i < children.count ? children[i] : nil
                if cell.contentView !== child { cell.contentView = nil }
            }
            for (i, child) in children.enumerated() {
                let cell = grid.cell(atColumnIndex: i % n, rowIndex: i / n)
                if cell.contentView !== child { cell.contentView = child }
            }
        }
        super.updateConstraints()
    }
}

@MainActor private protocol StackContainer: WorkspaceContainer { var contentStack: WorkspaceStack { get } }
extension StackContainer {
    func insertWorkspaceChild(_ view: NSView, before: NSView?) throws { try WorkspaceLayout.insert(view, into: contentStack, before: before) }
    func removeWorkspaceChild(_ view: NSView) { view.removeFromSuperview() }
}
private final class TopStack: WorkspaceStack { override var isFlipped: Bool { true } }
private final class TopClip: NSClipView { override var isFlipped: Bool { true } }

@MainActor private final class WorkspaceScroll: NSScrollView, StackContainer, WorkspaceEventSource {
    let contentStack: WorkspaceStack = TopStack()
    var emit: ((String, Any) -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = true
        contentView = TopClip()
        drawsBackground = false
        contentStack.orientation = .vertical; contentStack.alignment = .leading; contentStack.fillCrossAxis = true
        contentStack.setHuggingPriority(.required, for: .vertical)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        documentView = contentStack
        NSLayoutConstraint.activate([contentStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor), contentStack.widthAnchor.constraint(equalTo: contentView.widthAnchor)])
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func scrolled() {
        let offset = contentView.bounds.origin
        emit?("scroll", ["x": offset.x, "y": offset.y])
    }
}

@MainActor private final class WorkspaceMaterial: NSVisualEffectView, StackContainer, WorkspaceProperties {
    let contentStack = WorkspaceStack()
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .sidebar; blendingMode = .withinWindow
        contentStack.orientation = .vertical; contentStack.alignment = .leading; contentStack.fillCrossAxis = true
        WorkspaceLayout.pin(contentStack, to: self)
    }
    required init?(coder: NSCoder) { nil }
    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        guard key == "material" else { return false }
        switch try decode(String.self, json) ?? "sidebar" {
        case "sidebar": material = .sidebar
        case "content": material = .contentBackground
        case "header": material = .headerView
        case "popover": material = .popover
        default: throw WorkspaceError("Unknown visual effect material")
        }
        return true
    }
}

@MainActor private final class WorkspaceGlass: NSView, StackContainer {
    let contentStack = WorkspaceStack()
    override init(frame: NSRect) {
        super.init(frame: frame)
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.fillCrossAxis = true
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 18
            glass.contentView = contentStack
            WorkspaceLayout.pin(glass, to: self)
            contentStack.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([contentStack.widthAnchor.constraint(equalTo: glass.widthAnchor),
                                         contentStack.heightAnchor.constraint(equalTo: glass.heightAnchor)])
            return
        }
        #endif
        let panel = NSVisualEffectView()
        panel.material = .contentBackground
        panel.blendingMode = .withinWindow
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 18
        panel.layer?.masksToBounds = true
        WorkspaceLayout.pin(panel, to: self)
        WorkspaceLayout.pin(contentStack, to: panel)
    }
    required init?(coder: NSCoder) { nil }
}

@MainActor private final class WorkspaceImage: NSImageView, WorkspaceProperties {
    struct Source: Decodable { let symbol, fileURL: String?; let description: String }
    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        guard key == "source" else { return false }
        guard let source = try decode(Source.self, json) else { image = nil; setAccessibilityLabel(nil); return true }
        let resolved: NSImage?
        switch (source.symbol, source.fileURL) {
        case (let symbol?, nil): resolved = NSImage(systemSymbolName: symbol, accessibilityDescription: source.description)
        case (nil, let raw?):
            guard let url = URL(string: raw), url.isFileURL else { throw WorkspaceError("Image URL must be a file URL") }
            resolved = NSImage(contentsOf: url)
        default: throw WorkspaceError("Choose one symbol or fileURL for the image")
        }
        guard let resolved else { throw WorkspaceError("Image source could not be loaded") }
        image = resolved; imageScaling = .scaleProportionallyUpOrDown; setAccessibilityLabel(source.description)
        return true
    }
}
