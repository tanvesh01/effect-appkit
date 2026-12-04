import SwiftUI

/// Stock native registrations for the TypeScript Picker, Menu, Toolbar and WindowCommands declarations.
@MainActor enum NativeAppChrome {
    #if os(macOS)
    private struct TitleBarProps: Decodable { var toolbarStyle: WindowTitleBar.Style? }
    private static let titleBar = [
        NativeViewRegistration(name: "EffectSwiftUI.WindowTitleBar", container: { (props: TitleBarProps, _: @escaping @MainActor (Never) -> Void, children) in
            WindowTitleBar(style: props.toolbarStyle, content: AnyView(HStack(spacing: 0) {
                ForEach(children.indices, id: \.self) { children[$0] }
            }.frame(maxWidth: .infinity, alignment: .leading)))
                .frame(width: 0, height: 0)
        })
    ]
    #else
    private static let titleBar: [NativeViewRegistration] = []
    #endif

    static let registrations: [NativeViewRegistration] = titleBar + [
        NativeViewRegistration(name: "EffectSwiftUI.Picker", event: .string) { (props: ChromePicker, emit) in
            let picker = Picker(props.title, selection: Binding(get: { props.selection }, set: { id in
                if id != props.selection, props.items.contains(where: { $0.id == id && $0.disabled != true }) { emit(id) }
            })) {
                ForEach(props.items, id: \.id) { item in
                    item.label.tag(item.id).disabled(item.disabled == true)
                }
            }
            if props.adaptiveSegmented == true {
                ViewThatFits(in: .horizontal) {
                    picker.pickerStyle(.segmented).labelsHidden().fixedSize()
                    picker.pickerStyle(.menu).labelsHidden().fixedSize()
                }
            } else { picker }
        },
        NativeViewRegistration(name: "EffectSwiftUI.Menu", event: .string) { (props: ChromeMenu, emit) in
            if let symbol = props.systemImage {
                Menu { actions(props.items, emit) } label: { Image(systemName: symbol).frame(width: 30, height: 30) }
                    #if os(macOS)
                    .menuStyle(.borderlessButton)
                    #endif
                    .menuIndicator(.hidden).fixedSize().accessibilityLabel(Text(verbatim: props.title)).help(props.title)
            } else { Menu(props.title) { actions(props.items, emit) } }
        },
        NativeViewRegistration(name: "EffectSwiftUI.Toolbar", event: .string) { (props: ChromeToolbar, emit, children) in
            let toolbar = content(children).toolbar {
                ToolbarItemGroup(placement: props.navigation == true ? .navigation : .primaryAction) { actions(props.items, emit) }
            }
            if props.hiddenBackground == true {
                #if os(macOS)
                toolbar.toolbarBackground(.hidden, for: .windowToolbar)
                #else
                toolbar.toolbarBackground(.hidden, for: .navigationBar)
                #endif
            } else { toolbar }
        },
        NativeViewRegistration(name: "EffectSwiftUI.WindowCommands", event: .string) { (props: ChromeMenu, emit, children) in
            #if os(macOS)
            content(children).focusedSceneValue(\.effectCommands, FocusedActions(menu: props, emit: emit))
            #else
            VStack {
                Menu(props.title) { actions(props.items, emit) }
                content(children)
            }
            #endif
        }
    ] + windowRegistrations

    #if os(macOS)
    private struct Empty: Decodable {}
    private static let windowRegistrations = [
        NativeViewRegistration(name: "EffectSwiftUI.HSplitView", container: { (_: Empty, _: @escaping @MainActor (Never) -> Void, children) in
            HSplitView { ForEach(children.indices, id: \.self) { children[$0] } }
        }),
        NativeViewRegistration(name: "EffectSwiftUI.WindowSubtitle", container: { (subtitle: String, _: @escaping @MainActor (Never) -> Void, children) in
            content(children).background { WindowSubtitle(value: subtitle).frame(width: 0, height: 0) }
        })
    ]
    #else
    private static let windowRegistrations: [NativeViewRegistration] = []
    #endif

    private static func content(_ children: [AnyView]) -> some View {
        VStack { ForEach(children.indices, id: \.self) { children[$0] } }
    }

    fileprivate static func actions(_ items: [ChromeItem], _ emit: @escaping @MainActor (String) -> Void) -> some View {
        ForEach(items, id: \.id) { item in
            if let checked = item.checked {
                Toggle(isOn: Binding(get: { checked }, set: { if $0 != checked { emit(item.id) } })) { item.label }
                    .disabled(item.disabled == true)
            } else { Button { emit(item.id) } label: { item.label }.disabled(item.disabled == true) }
        }
    }
}

private extension ChromeItem {
    @ViewBuilder var label: some View {
        if let systemImage { Label(title, systemImage: systemImage) } else { Text(verbatim: title) }
    }
}

#if os(macOS)
// EffectWindow uses hiddenTitleBar. Keep the stock title visible while this declaration is mounted.
private struct WindowSubtitle: NSViewRepresentable {
    let value: String
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) { view.value = value }

    final class Anchor: NSView {
        var value = "" { didSet { if original != nil { window?.subtitle = value } } }
        private var original: (visibility: NSWindow.TitleVisibility, subtitle: String)?

        override func viewWillMove(toWindow next: NSWindow?) {
            if let original {
                window?.subtitle = original.subtitle
                window?.titleVisibility = original.visibility
            }
            original = nil
            super.viewWillMove(toWindow: next)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // AppKit applies the scene's style during attachment. Read it after that pass.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window, original == nil else { return }
                original = (window.titleVisibility, window.subtitle)
                window.titleVisibility = .visible
                window.subtitle = value
            }
        }
    }
}

private struct FocusedActions: FocusedValueKey {
    typealias Value = Self
    let menu: ChromeMenu
    let emit: @MainActor (String) -> Void
}

private extension FocusedValues {
    var effectCommands: FocusedActions? {
        get { self[FocusedActions.self] }
        set { self[FocusedActions.self] = newValue }
    }
}

/// Add to a macOS scene's commands to show the active window's Effect actions under Window.
public struct EffectWindowCommands: Commands {
    @FocusedValue(\.effectCommands) private var actions
    public init() {}
    public var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            if let actions {
                Menu(actions.menu.title) { NativeAppChrome.actions(actions.menu.items, actions.emit) }
            }
        }
    }
}
#endif
