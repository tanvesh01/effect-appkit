import AppKit

private struct ChromeAction: Decodable, Equatable {
    let id, title: String
    let symbol, key: String?
    let checked, disabled: Bool?

    @MainActor var image: NSImage? {
        symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: title) }
    }
}

private struct WindowRequest: Decodable {
    enum Action: String, Decodable { case minimize, zoom, close }
    let id: String
    let action: Action
}

@MainActor
private final class PresentationFocus {
    weak var window: NSWindow?
    weak var responder: NSResponder?

    init(_ window: NSWindow) {
        self.window = window
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
           let field = editor.delegate as? NSView {
            responder = field
        } else {
            responder = window.firstResponder
        }
    }

    func restore() {
        guard let window, let responder else { return }
        if let view = responder as? NSView, view.window !== window { return }
        window.makeFirstResponder(responder)
    }
}

@MainActor
final class WorkspaceChrome: NSView, WorkspaceContainer, WorkspaceProperties, WorkspaceEventSource,
                             NSToolbarDelegate, NSPopoverDelegate {
    var emit: ((String, Any) -> Void)?
    private let kind: String
    private let body = WorkspaceStack()
    private var pages: [NSView] = []
    private var page = 0
    private var title: String?
    private var message = ""
    private var detail = ""
    private var items: [ChromeAction] = []
    private var toolbarActions: [ChromeAction] = []
    private var commands: [ChromeAction] = []
    private var pendingRequest: WindowRequest?
    private var performedRequests: Set<String> = []

    private weak var boundWindow: NSWindow?
    private var previousTitle: String?
    private var previousToolbar: NSToolbar?
    private var installedToolbar: NSToolbar?
    private var commandBranch: NSMenuItem?
    private weak var fallbackMenu: NSMenu?

    private var trigger: NSButton?
    private var sheet: NSWindow?
    private var popover: NSPopover?
    weak var surface: EffectAppKitView?
    private var presented: Bool?
    private var presentationFocus: PresentationFocus?
    private var suppressDismiss = false
    private weak var waitingWindow: NSWindow?

    init(kind: String) {
        self.kind = kind
        super.init(frame: .zero)
        body.orientation = .vertical
        body.alignment = .leading
        body.fillCrossAxis = kind == "desktop" || kind == "navigation"
        body.distribution = .fill
        switch kind {
        case "desktop", "navigation": pin(body)
        case "menuButton":
            let button = NSPopUpButton(frame: .zero, pullsDown: true)
            trigger = button
            refreshMenuButton()
            pin(button)
        default:
            let button = NSButton(title: "", target: self, action: #selector(present(_:)))
            trigger = button
            pin(button)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(kind:)") }

    private func pin(_ view: NSView) {
        addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: view.leadingAnchor), trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topAnchor.constraint(equalTo: view.topAnchor), bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func insertWorkspaceChild(_ view: NSView, before: NSView?) throws {
        guard kind == "desktop" || kind == "navigation" || kind == "sheet" || kind == "popover" else {
            throw WorkspaceError("\(kind) cannot contain children")
        }
        if kind == "navigation" {
            if let before, !pages.contains(before) { throw WorkspaceError("Invalid navigation anchor") }
            if before === view { return }
            pages.removeAll { $0 === view }
            pages.insert(view, at: before.flatMap(pages.firstIndex(of:)) ?? pages.endIndex)
            showPage()
        } else {
            if let before, !body.arrangedSubviews.contains(before) { throw WorkspaceError("Invalid \(kind) anchor") }
            if before === view { return }
            view.removeFromSuperview()
            body.insertArrangedSubview(view, at: before.flatMap(body.arrangedSubviews.firstIndex(of:)) ?? body.arrangedSubviews.count)
        }
    }

    func removeWorkspaceChild(_ view: NSView) {
        if kind == "navigation" {
            pages.removeAll { $0 === view }
            showPage()
        } else if body.arrangedSubviews.contains(view) {
            body.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func showPage() {
        let next = pages.indices.contains(page) ? pages[page] : nil
        let current = body.arrangedSubviews.first
        guard current !== next else { return }
        current?.removeFromSuperview()
        if let next { body.addArrangedSubview(next) }
    }

    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        func decode<T: Decodable>(_ type: T.Type) throws -> T? {
            do { return try JSONDecoder().decode(T?.self, from: Data(json.utf8)) }
            catch { throw WorkspaceError("Invalid \(kind).\(key): \(error)") }
        }
        switch (kind, key) {
        case ("desktop", "title"):
            title = try decode(String.self)
            if let window = boundWindow { applyTitle(to: window) }
        case ("popover", "title"), ("sheet", "title"), ("alert", "title"), ("menuButton", "title"):
            title = try decode(String.self)
            if kind == "menuButton" { refreshMenuButton() } else { trigger?.title = title ?? "" }
        case ("sheet", "presented"), ("popover", "presented"):
            presented = try decode(Bool.self)
            trigger?.isEnabled = presented == nil
            if presented == true { schedulePresentation() } else { reconcilePresentation() }
        case ("desktop", "toolbar"):
            let actions = try decode([ChromeAction].self) ?? []
            if actions != toolbarActions {
                toolbarActions = actions
                if let window = boundWindow { applyToolbar(to: window) }
            }
        case ("desktop", "commands"):
            let actions = try decode([ChromeAction].self) ?? []
            if actions != commands { commands = actions; refreshCommands() }
        case ("desktop", "contextMenu"):
            let actions = try decode([ChromeAction].self) ?? []
            menu = actions.isEmpty ? nil : actionMenu(actions)
        case ("desktop", "windowAction"):
            pendingRequest = try decode(WindowRequest.self)
            performWindowRequest()
        case ("menuButton", "items"), ("alert", "items"):
            items = try decode([ChromeAction].self) ?? []
            if kind == "menuButton" { refreshMenuButton() }
        case ("alert", "message"): message = try decode(String.self) ?? ""
        case ("alert", "detail"): detail = try decode(String.self) ?? ""
        case ("navigation", "page"):
            page = try decode(Int.self) ?? 0
            showPage()
        default: return false
        }
        return true
    }

    private func actionMenu(_ actions: [ChromeAction], title: String = "") -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false // The Effect model owns item availability.
        for action in actions {
            let item = menu.addItem(withTitle: action.title, action: #selector(menuAction(_:)), keyEquivalent: action.key ?? "")
            item.target = self
            item.representedObject = action.id
            item.image = action.image
            item.state = action.checked == true ? .on : .off
            item.isEnabled = action.disabled != true
        }
        return menu
    }

    private func refreshMenuButton() {
        guard let button = trigger as? NSPopUpButton else { return }
        button.autoenablesItems = false
        (button.cell as? NSPopUpButtonCell)?.altersStateOfSelectedItem = false
        let menu = actionMenu(items)
        // Pull-down buttons reserve the first item as their non-selectable title.
        menu.insertItem(withTitle: title ?? "", action: nil, keyEquivalent: "", at: 0)
        button.menu = menu
    }

    @objc private func menuAction(_ item: NSMenuItem) {
        guard item.isEnabled, window != nil, let id = item.representedObject as? String else { return }
        emit?("action", id)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let old = window, old !== newWindow {
            if old === boundWindow {
                NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: old)
                NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: old)
                removeCommands()
                if let previousTitle, old.title == title { old.title = previousTitle }
                if let installedToolbar, old.toolbar === installedToolbar { old.toolbar = previousToolbar }
                previousTitle = nil
                previousToolbar = nil
                installedToolbar = nil
                boundWindow = nil
            }
            stopWaitingForWindow()
            closePresentation(notify: false)
            if kind == "sheet" || kind == "popover" { body.removeFromSuperview() }
            presentationFocus?.restore()
            presentationFocus = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if presented == true { schedulePresentation() }
        guard kind == "desktop", let window, window !== boundWindow else { return }
        boundWindow = window
        NotificationCenter.default.addObserver(self, selector: #selector(becameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(resignedKey(_:)), name: NSWindow.didResignKeyNotification, object: window)
        applyTitle(to: window)
        applyToolbar(to: window)
        refreshCommands()
        performWindowRequest()
    }

    private func applyTitle(to window: NSWindow) {
        if let title {
            if previousTitle == nil { previousTitle = window.title }
            window.title = title
        } else if let previousTitle {
            window.title = previousTitle
            self.previousTitle = nil
        }
    }

    private func performWindowRequest() {
        guard let window = boundWindow, let request = pendingRequest else { return }
        pendingRequest = nil
        guard performedRequests.insert(request.id).inserted else { return }
        switch request.action {
        case .close: window.performClose(nil)
        case .minimize: window.performMiniaturize(nil)
        case .zoom: window.performZoom(nil)
        }
    }

    private func applyToolbar(to window: NSWindow) {
        if toolbarActions.isEmpty {
            if let installedToolbar, window.toolbar === installedToolbar { window.toolbar = previousToolbar }
            installedToolbar = nil
            previousToolbar = nil
        } else {
            if installedToolbar == nil { previousToolbar = window.toolbar }
            // AppKit shares configuration between toolbars with the same identifier.
            let toolbar = NSToolbar(identifier: "EffectAppKit.\(UUID().uuidString)")
            toolbar.delegate = self
            toolbar.displayMode = .iconAndLabel
            installedToolbar = toolbar
            window.toolbar = toolbar
        }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarActions.indices.map { NSToolbarItem.Identifier("action.\($0)") }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let index = Int(identifier.rawValue.dropFirst("action.".count)), toolbarActions.indices.contains(index) else { return nil }
        let action = toolbarActions[index]
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = action.title
        item.paletteLabel = action.title
        item.image = action.image
        item.toolTip = action.title
        item.tag = index
        item.target = self
        item.action = #selector(toolbarAction(_:))
        return item
    }

    @objc private func toolbarAction(_ item: NSToolbarItem) {
        guard let installedToolbar, item.toolbar === installedToolbar, toolbarActions.indices.contains(item.tag) else { return }
        emit?("action", toolbarActions[item.tag].id)
    }

    @objc private func becameKey(_ note: Notification) { refreshCommands() }
    @objc private func resignedKey(_ note: Notification) { removeCommands() }

    private func refreshCommands() {
        removeCommands()
        guard boundWindow?.isKeyWindow == true, !commands.isEmpty else { return }
        let root: NSMenu
        if let existing = NSApp.mainMenu {
            root = existing
        } else {
            // Embedders (including a plain Swift executable) need not supply an application menu.
            root = NSMenu()
            let appItem = root.addItem(withTitle: "", action: nil, keyEquivalent: "")
            let appMenu = NSMenu()
            appMenu.addItem(withTitle: "Quit \(ProcessInfo.processInfo.processName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            appItem.submenu = appMenu
            NSApp.mainMenu = root
            fallbackMenu = root
        }
        let branch = root.addItem(withTitle: "Commands", action: nil, keyEquivalent: "")
        let submenu = actionMenu(commands, title: "Commands")
        for item in submenu.items { item.action = #selector(commandAction(_:)) }
        branch.submenu = submenu
        commandBranch = branch
    }

    @objc private func commandAction(_ item: NSMenuItem) {
        guard boundWindow?.isKeyWindow == true, let commandBranch, item.menu === commandBranch.submenu,
              commandBranch.menu === NSApp.mainMenu else { return }
        menuAction(item)
    }

    private func removeCommands() {
        if let commandBranch { commandBranch.menu?.removeItem(commandBranch) }
        commandBranch = nil
        if let fallbackMenu, NSApp.mainMenu === fallbackMenu, fallbackMenu.numberOfItems == 1 { NSApp.mainMenu = nil }
        fallbackMenu = nil
    }

    private func stopWaitingForWindow() {
        if let waitingWindow {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didUpdateNotification, object: waitingWindow)
            NotificationCenter.default.removeObserver(self, name: NSWindow.didEndSheetNotification, object: waitingWindow)
            self.waitingWindow = nil
        }
    }

    private func schedulePresentation() {
        guard window != nil else { return }
        if let surface { surface.schedulePresentation(self) }
        else { DispatchQueue.main.async { [weak self] in self?.reconcilePresentation() } }
    }

    @objc func reconcilePresentation() {
        guard presented == true else {
            stopWaitingForWindow()
            if presented == false { closePresentation(notify: false) }
            return
        }
        guard let window, let trigger, sheet == nil, popover == nil else { return }
        guard window.isVisible, window.attachedSheet == nil else {
            if waitingWindow !== window {
                waitingWindow = window
                for name in [NSWindow.didUpdateNotification, NSWindow.didEndSheetNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(reconcilePresentation), name: name, object: window)
                }
            }
            return
        }
        stopWaitingForWindow()
        window.contentView?.layoutSubtreeIfNeeded()
        present(trigger)
    }

    @objc private func present(_ sender: NSButton) {
        guard presented != false, let window, sheet == nil, popover == nil, window.attachedSheet == nil else { return }
        if let surface, !surface.ownsPresentationAnchor(self) { return }
        let focus = PresentationFocus(window)
        if kind == "alert" {
            let alert = NSAlert()
            alert.messageText = message
            alert.informativeText = detail
            let choices = items
            for choice in choices {
                let button = alert.addButton(withTitle: choice.title)
                if let key = choice.key { button.keyEquivalent = key; button.keyEquivalentModifierMask = .command }
                if let image = choice.image { button.image = image; button.imagePosition = .imageLeading }
            }
            let panel = alert.window
            sheet = panel
            alert.beginSheetModal(for: window) { [weak self, weak panel] result in
                focus.restore()
                guard let self, let panel, self.sheet === panel else { return }
                self.sheet = nil
                let index = result.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
                if self.window === window, choices.indices.contains(index) { self.emit?("action", choices[index].id) }
            }
            return
        }
        presentationFocus = focus
        suppressDismiss = false
        let done = NSButton(title: "Done", target: self, action: #selector(dismissPresentation(_:)))
        done.keyEquivalent = "\u{1b}"
        let content = NSStackView(views: [body, done])
        content.orientation = .vertical
        content.alignment = .leading
        content.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        let controller = NSViewController()
        controller.view = content
        let fit = content.fittingSize
        controller.preferredContentSize = NSSize(width: max(180, fit.width), height: max(80, fit.height))
        content.setFrameSize(controller.preferredContentSize)
        if kind == "popover" {
            let bubble = NSPopover()
            bubble.contentViewController = controller
            bubble.behavior = .transient
            bubble.delegate = self
            popover = bubble
            bubble.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        } else {
            let panel = NSPanel(contentViewController: controller)
            panel.styleMask = [.titled]
            panel.title = title ?? ""
            sheet = panel
            window.beginSheet(panel) { [weak self, weak panel] _ in
                guard let self, let panel, self.sheet === panel else { return }
                self.sheet = nil
                self.finishedPresentation()
            }
        }
        surface?.didPresent(body, from: self)
    }

    @objc private func dismissPresentation(_ sender: NSButton) {
        guard let window = body.window, sender.window === window, !suppressDismiss else { return }
        if presented == true { emit?("dismiss", NSNull()) }
        else { closePresentation(notify: true) }
    }

    private func closePresentation(notify: Bool) {
        guard sheet != nil || popover != nil else { return }
        if !notify { suppressDismiss = true }
        surface?.didDismiss(body)
        if let sheet { sheet.sheetParent?.endSheet(sheet) }
        popover?.close()
    }

    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        guard popover === self.popover, presented == true, !suppressDismiss else { return true }
        emit?("dismiss", NSNull())
        return false
    }

    func popoverWillClose(_ notification: Notification) {
        if let bubble = notification.object as? NSPopover, bubble === popover { surface?.didDismiss(body) }
    }

    func popoverDidClose(_ notification: Notification) {
        guard let bubble = notification.object as? NSPopover, bubble === popover else { return }
        popover = nil
        finishedPresentation()
    }

    private func finishedPresentation() {
        surface?.didDismiss(body)
        body.removeFromSuperview()
        presentationFocus?.restore()
        presentationFocus = nil
        if !suppressDismiss { emit?("dismiss", NSNull()) }
        // A false → true update may arrive during the native closing animation.
        if presented == true { DispatchQueue.main.async { [weak self] in self?.reconcilePresentation() } }
    }
}
