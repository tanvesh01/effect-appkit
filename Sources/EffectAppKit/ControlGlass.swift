import AppKit

/// The real button fills the capsule, including its padding, for mouse tracking, keyboard focus and AX.
@MainActor
class GlassPushButton: NSButton {
    var usesGlassInsets = false {
        didSet { if usesGlassInsets != oldValue { invalidateIntrinsicContentSize() } }
    }
    override var alignmentRectInsets: NSEdgeInsets {
        usesGlassInsets ? NSEdgeInsetsZero : super.alignmentRectInsets
    }
    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        guard usesGlassInsets else { return size }
        return NSSize(width: size.width + 24, height: max(28, size.height + 8))
    }
}

@MainActor
final class ControlGlass: NSView {
    let control: NSControl
    private lazy var extraWidth = control.widthAnchor.constraint(equalTo: widthAnchor)
    private lazy var extraHeight = control.heightAnchor.constraint(equalTo: heightAnchor)
    private let wasBordered, wasBezeled, drewBackground: Bool
    private let checkbox: Bool
    private var effect: NSView?

    private var style: Style?
    private var push: GlassPushButton? { checkbox ? nil : control as? GlassPushButton }
    override var alignmentRectInsets: NSEdgeInsets {
        style == nil ? control.alignmentRectInsets : NSEdgeInsetsZero
    }

    init(_ control: NSControl, checkbox: Bool = false) {
        self.control = control
        self.checkbox = checkbox
        let field = control as? NSTextField
        wasBordered = field?.isBordered ?? (control as? NSButton)?.isBordered ?? false
        wasBezeled = field?.isBezeled ?? false
        drewBackground = field?.drawsBackground ?? false
        // Keep the control attached across style changes, including while a field editor is live.
        super.init(frame: .zero)
        setAccessibilityElement(false)
        addSubview(control)
        control.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            control.centerXAnchor.constraint(equalTo: centerXAnchor), control.centerYAnchor.constraint(equalTo: centerYAnchor),
            extraWidth, extraHeight
        ])
    }

    required init?(coder: NSCoder) { nil }

    enum Style: String, Decodable { case glass, glassProminent }

    func apply(_ json: String) throws {
        let next = try JSONDecoder().decode(Style?.self, from: Data(json.utf8))
        guard next != .glassProminent || push != nil else { throw WorkspaceError("glassProminent requires a push button") }
        guard style != next else { return }
        style = next
        setStyle(next)
    }

    private func setStyle(_ style: Style?) {
        let styled = style != nil
        if let button = control as? NSButton, !checkbox {
            button.isBordered = styled ? false : wasBordered
            push?.usesGlassInsets = styled
            if !styled { button.contentTintColor = nil }
        } else if let field = control as? NSTextField {
            field.isBordered = styled ? false : wasBordered
            field.isBezeled = styled ? false : wasBezeled
            field.drawsBackground = !styled && drewBackground
        }
        extraWidth.constant = styled && push == nil ? -18 : 0
        extraHeight.constant = styled && push == nil ? -8 : 0
        if styled, effect == nil {
            let background = Self.makeEffect()
            background.setAccessibilityElement(false)
            background.frame = bounds
            background.autoresizingMask = [.width, .height]
            addSubview(background, positioned: .below, relativeTo: control)
            effect = background
            wantsLayer = true
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateAppearance),
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        } else if !styled {
            NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
            effect?.removeFromSuperview()
            effect = nil
            layer?.backgroundColor = nil
            layer?.borderWidth = 0
            layer?.cornerRadius = 0
        }
        updateAppearance()
        needsLayout = true
    }

    private static func makeEffect() -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            #if compiler(>=6.4)
            if #available(macOS 27, *) { glass.effectIsInteractive = true }
            #endif
            return glass
        }
        #endif
        let material = NSVisualEffectView()
        material.material = .contentBackground
        material.blendingMode = .withinWindow
        material.wantsLayer = true
        material.layer?.masksToBounds = true
        return material
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    @objc func updateAppearance() {
        guard let effect, let style else { return }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let prominent = style == .glassProminent && control.isEnabled
        effect.isHidden = reduced
        effect.alphaValue = control.isEnabled ? 1 : 0.45
        #if compiler(>=6.2)
        if #available(macOS 26, *), let glass = effect as? NSGlassEffectView {
            glass.tintColor = prominent ? .controlAccentColor : nil
        }
        #endif
        push?.contentTintColor = prominent ? .alternateSelectedControlTextColor : nil
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill: NSColor
            if prominent { fill = .controlAccentColor.withAlphaComponent(reduced ? 1 : 0.72) }
            else if reduced { fill = .controlBackgroundColor }
            else { fill = .labelColor.withAlphaComponent(control.isEnabled ? 0.09 : 0.04) }
            layer?.backgroundColor = fill.cgColor
            let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(contrast ? 0.55 : control.isEnabled ? 0.22 : 0.12).cgColor
            layer?.borderWidth = 1
        }
    }

    override func layout() {
        super.layout()
        guard let effect else { return }
        let radius = min(bounds.width, bounds.height) / 2
        layer?.cornerRadius = radius
        #if compiler(>=6.2)
        if #available(macOS 26, *), let glass = effect as? NSGlassEffectView {
            if glass.cornerRadius != radius { glass.cornerRadius = radius }
            return
        }
        #endif
        effect.layer?.cornerRadius = radius
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit === self || (effect.map { hit === $0 || hit.isDescendant(of: $0) } ?? false) ? control : hit
    }
}
