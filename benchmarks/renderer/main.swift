import AppKit
import SwiftUI
import JavaScriptCore
import QuartzCore
#if APPKIT
import EffectAppKit
#else
import EffectSwiftUI
#endif

@MainActor enum Driver {
    static var send: ((String) -> Void)?
    static var js: JSContext?
}
struct Capture: Decodable {
    init(from decoder: Decoder) throws { MainActor.assumeIsolated { Driver.js = JSContext.current() } }
}
struct ListProps: Decodable { let ids: [Int] }
@MainActor func capture(_ p: Capture, _ send: @escaping @MainActor (String) -> Void) -> some View {
    Driver.send = send
    return Color.clear.frame(width: 1, height: 1)
}
@MainActor func run() throws {
    let args = CommandLine.arguments, n = Int(args[2])!, work = args[3], custom = args[4] == "custom"
    let script = "globalThis.benchN=\(n); globalThis.benchWork='\(work)'; globalThis.benchCustom=\(custom);\n" + (try String(contentsOfFile: args[1], encoding: .utf8))
    let app = NSApplication.shared; app.setActivationPolicy(.accessory); app.finishLaunching()
    #if APPKIT
    let list = NativeViewRegistration(name: "List", make: { (_: ListProps, _: @escaping @MainActor (String) -> Void) -> NSStackView in
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8; return stack
    }, update: { _,_ in }, insertChild: { $0.insertArrangedSubview($1, at: $2) }, removeChild: { $0.removeArrangedSubview($1) })
    let surface = EffectAppKitSurface(script: script, registrations: [NativeViewRegistration(name: "Driver", content: capture), list])
    #else
    let list = NativeViewRegistration(name: "List", container: { (p: ListProps, _: @escaping @MainActor (String) -> Void, views: [AnyView]) in
        VStack(alignment: .leading, spacing: 8) { ForEach(Array(zip(p.ids, views)), id: \.0) { $0.1 } }
    })
    let surface = EffectSwiftUISurface(script: script, registrations: [NativeViewRegistration(name: "Driver", content: capture), list])
    #endif
    let view = NSHostingView(rootView: surface); let size = NSSize(width: 300, height: 30*n+80)
    let window = NSWindow(contentRect: NSRect(origin: .zero,size:size), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view; window.setContentSize(size); window.setFrameOrigin(NSPoint(x:-5000,y:0)); window.orderBack(nil)
    func paint() { view.layoutSubtreeIfNeeded(); window.displayIfNeeded(); CATransaction.flush() }
    let until = Date(timeIntervalSinceNow: 3)
    while Driver.send == nil && Date() < until { paint(); RunLoop.current.run(until:Date(timeIntervalSinceNow:0.002)) }
    guard let send = Driver.send, let js = Driver.js, let stats = js.objectForKeyedSubscript("benchStats") else { fatalError("No Effect driver") }
    func count(_ key:String) -> Int32 { stats.objectForKeyedSubscript(key).toInt32() }
    var references = [Bool: Data]()
    func check(_ b: Bool) {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let frame = Data(bytes:rep.bitmapData!, count:rep.bytesPerRow*rep.pixelsHigh)
        if let reference = references[b] {
            precondition(frame == reference, "Rendered output did not return to the same state")
        } else {
            if let opposite = references[!b] { precondition(opposite != frame, "Native output did not change") }
            references[b] = frame
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(args[1]).\(work).\(args[4]).\(b).png"))
        }
    }
    paint()
    let clock = { DispatchTime.now().uptimeNanoseconds }
    let key = work == "toggle" ? "checked" : "insert"
    let created = count("create")
    for i in 0..<(Int(args[5])!+8) { autoreleasepool {
        let before = count(key), t = clock(); send("step")
        while count(key) == before && clock()-t < 500_000_000 { CFRunLoopRunInMode(.defaultMode,0,true) }
        let patch = clock(); paint(); let complete = clock(); check(i%2 == 0)
        precondition(count("create") == created && count(key)>before,"unexpected remount or missed patch")
        if i>=8 { print("\(work),\(args[4]),\(n),\(i-8),\(patch-t),\(complete-t),\(count(key)-before)") }
    } }
    window.orderOut(nil)
}
try MainActor.assumeIsolated { try run() }
