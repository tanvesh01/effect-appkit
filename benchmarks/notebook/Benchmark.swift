import AppKit
import ApplicationServices
import Foundation

struct BenchFailure: Error, CustomStringConvertible { let description: String; init(_ s: String) {description=s} }
private func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
private func seconds(_ t: UInt64) -> Double { Double(t)/1e9 }
private func pause(_ ms: UInt64) async throws { try await Task.sleep(nanoseconds: ms*1_000_000) }
private func attr(_ el: AXUIElement, _ key: String) -> CFTypeRef? { var out: CFTypeRef?; return AXUIElementCopyAttributeValue(el,key as CFString,&out) == .success ? out : nil }
private func namedBoxes(_ pid: pid_t) throws -> [AXUIElement] {
    guard let w=(attr(AXUIElementCreateApplication(pid),kAXWindowsAttribute) as? [AXUIElement])?.first else {throw BenchFailure("no notebook window")}
    var boxes=[AXUIElement](); func visit(_ e:AXUIElement) {
        if (attr(e,kAXRoleAttribute) as? String)=="AXCheckBox", [kAXTitleAttribute,kAXDescriptionAttribute].contains(where:{(attr(e,$0) as? String)=="Post the cards from the old town"}) { boxes.append(e); return }
        for c in attr(e,kAXChildrenAttribute) as? [AXUIElement] ?? [] {visit(c)}
    }; visit(w)
    func x(_ e:AXUIElement)->CGFloat {var p=CGPoint.zero; if let a=attr(e,kAXPositionAttribute){AXValueGetValue(a as! AXValue,.cgPoint,&p)};return p.x}
    guard boxes.count == 2 else {throw BenchFailure("expected queue and reader checkbox, found \(boxes.count)")};return boxes.sorted{x($0)<x($1)}
}
private func state(_ box:AXUIElement) -> Bool? {(attr(box,kAXValueAttribute) as? NSNumber)?.boolValue}
private func firstFrame(_ f:Frames, _ start:UInt64) async throws -> UInt64 {
    while now()-start<10_000_000_000 { if let t=f.times(from:start,to:now()).first {return t};try await pause(4) }; throw BenchFailure("no changed task-list frame after event")
}
@main struct AppBench {
    @MainActor static func measure(_ side:String, pass:Int, root:URL) async throws {
        let base = root.appendingPathComponent(side), process = Process()
        let bundle = base.appendingPathComponent("NotebookBench.app")
        guard let executable = Bundle(url: bundle)?.executableURL else { throw BenchFailure("Missing notebook executable in \(bundle.path)") }
        let script = base.appendingPathComponent("workspace.js").path
        let profile = ProcessInfo.processInfo.environment["INSTRUMENTS"] == "1"
        let before = profile ? Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier)) : []
        process.executableURL = profile ? URL(fileURLWithPath: "/usr/bin/xcrun") : executable
        if profile { process.currentDirectoryURL = FileManager.default.temporaryDirectory }
        process.arguments = profile ? ["xctrace", "record", "--template", "SwiftUI", "--no-prompt", "--output",
            base.appendingPathComponent("swiftui.trace").path, "--launch", "--", executable.path, script] : [script]
        let log = base.appendingPathComponent("pass-\(pass).log")
        try Data().write(to: log)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        process.standardError = handle
        process.standardOutput = handle
        try process.run()
        defer {
            if profile {
                if process.isRunning { process.interrupt() }
                process.waitUntilExit()
            } else if process.isRunning { process.terminate() }
        }
        var target: NSRunningApplication?
        if profile {
            let deadline = now() + 25_000_000_000
            while target == nil && process.isRunning && now() < deadline {
                target = NSWorkspace.shared.runningApplications.first {
                    !before.contains($0.processIdentifier) && $0.executableURL?.path == executable.path
                }
                if target == nil { try await pause(100) }
            }
        } else {
            try await pause(650)
            target = NSRunningApplication(processIdentifier: process.processIdentifier)
        }
        guard let app = target else { throw BenchFailure("Notebook did not launch; see \(log.path)") }
        defer { if !app.isTerminated { app.terminate() } }
        let pid = app.processIdentifier
        app.activate(options:[.activateAllWindows])
        let ui=try NotebookUI(pid:pid); try ui.prepare(); defer {ui.cleanup()}
        let frames=try await Frames.start(pid:pid,windowTitle:"Travel Notebook Example",crop:CGRect(x:0.205,y:0.16,width:0.218,height:0.63)); try await pause(450)
        func output(_ op:String,_ item:Int,_ value:Double,_ extra:Double=0) {print("\(side),\(pass),\(op),\(item),\(value),\(extra)");fflush(stdout)}
        let searchOnly = ProcessInfo.processInfo.environment["SEARCH_ONLY"] == "1"
        let pairs = Int(ProcessInfo.processInfo.environment["SEARCH_PAIRS"] ?? "4")
        guard let pairs, (1...20).contains(pairs) else { throw BenchFailure("SEARCH_PAIRS must be 1...20") }
        do {
            for i in -1..<3 where !searchOnly {
                try ui.resetScroll();try await pause(350);let y=try ui.scrollValue(); let t=now(), tick:UInt64=16_666_667; var posts=[UInt64]()
                for j in 0..<48 { let due=t+UInt64(j)*tick, clock=now();if due>clock {try await Task.sleep(nanoseconds:due-clock)}; posts.append(now());try ui.scrollToFraction(Double(j+1)/120) }
                let end=now();try await pause(220);let next=try ui.scrollValue();guard next>y+0.001 else{throw BenchFailure("queue did not scroll: \(y) -> \(next)")}
                let changed=frames.times(from:posts[0],to:posts.last!);guard changed.count>=3 else{throw BenchFailure("insufficient visible scroll frames: \(changed.count)")}
                let elapsed=seconds(posts.last!-posts[0]);guard elapsed<0.90 else{throw BenchFailure("driver missed input cadence: \(elapsed)s")}
                if i>=0 { output("scrollHz",i,Double(changed.count-1)/seconds(changed.last!-changed.first!),next-y);output("scrollFirstMs",i,seconds(changed[0]-posts[0])*1000);output("scrollInputHz",i,47/elapsed);for (a,b) in zip(changed,changed.dropFirst()){output("scrollGapMs",i,seconds(b-a)*1000)} }; _=end
            }
            try ui.resetScroll(); try await pause(300); try ui.prepareSearch()
            for i in -2..<(2 * pairs) {
                let on=i%2==0;try await pause(330);let t=now();try ui.typeFilter(on);let changed=try await firstFrame(frames,t);try ui.verifyFilter(on);if i>=0 {output(on ? "filterOnMs":"filterOffMs",i,seconds(changed-t)*1000)}
            }
            if !searchOnly {
                try ui.resetScroll();try await pause(350);var boxes=try namedBoxes(pid);guard let original=state(boxes[0]),state(boxes[1])==original else{throw BenchFailure("checkbox panes disagree initially")}
                for i in -2..<8 {
                    try await pause(375);let expected=(i%2==0) ? !original : original;let t=now();guard AXUIElementPerformAction(boxes[0],kAXPressAction as CFString) == .success else{throw BenchFailure("could not press local Naples checkbox")};let changed=try await firstFrame(frames,t)
                    let until=now()+1_500_000_000; while boxes.contains(where:{state($0) != expected}) && now()<until {boxes=try namedBoxes(pid);try await pause(5)}
                    guard boxes.allSatisfy({state($0)==expected}) else {throw BenchFailure("local task edit did not commit in both panes")};if i>=0{output("taskEditMs",i,seconds(changed-t)*1000)}
                }
            }
        } catch {try? await frames.stop();throw error}
        try await frames.stop()
        app.terminate()
        for _ in 0..<100 {
            if app.isTerminated {
                if profile { process.waitUntilExit() }
                return
            }
            try await pause(20)
        }
        throw BenchFailure("test window did not close")
    }
    @MainActor static func main() async {
        let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath), prior=NSWorkspace.shared.frontmostApplication
        defer {prior?.activate(options:[])}
        let sides = Array(CommandLine.arguments.dropFirst())
        do {
            guard !sides.isEmpty else { throw BenchFailure("Pass one or more prepared SwiftUI fixture directories") }
            print("side,pass,metric,sample,value,scrollDelta")
            let orders = ProcessInfo.processInfo.environment["INSTRUMENTS"] == "1" ? [sides] : [sides, Array(sides.reversed())]
            for (pass, order) in orders.enumerated() {
                for side in order { try await measure(side, pass: pass + 1, root: root) }
            }
        } catch {
            FileHandle.standardError.write(Data("ERROR: \(error)\n".utf8))
            prior?.activate(options:[]); exit(1)
        }
    }
}
