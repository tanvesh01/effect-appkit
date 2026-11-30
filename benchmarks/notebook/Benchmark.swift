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
    while now()-start<2_000_000_000 { if let t=f.times(from:start,to:now()).first {return t};try await pause(4) }; throw BenchFailure("no changed task-list frame after event")
}
@main struct AppBench {
    @MainActor static func measure(_ side:String, pass:Int, root:URL) async throws {
        let base=root.appendingPathComponent(side), config=NSWorkspace.OpenConfiguration();config.activates=true;config.arguments=[base.appendingPathComponent("workspace.js").path]
        let app:NSRunningApplication = try await withCheckedThrowingContinuation { c in
            NSWorkspace.shared.openApplication(at:base.appendingPathComponent("NotebookBench.app"),configuration:config) { a,e in
                if let a {c.resume(returning:a)} else {c.resume(throwing:e ?? BenchFailure("launch failed"))}
            }
        }
        defer { if !app.isTerminated { app.terminate() } }; let pid=app.processIdentifier
        try await pause(650); let ui=try NotebookUI(pid:pid); try ui.prepare(); defer {ui.cleanup()}
        let frames=try await Frames.start(pid:pid,windowTitle:"Travel Notebook Example",crop:CGRect(x:0.205,y:0.16,width:0.218,height:0.63)); try await pause(450)
        app.activate(options:[.activateAllWindows])
        func output(_ op:String,_ item:Int,_ value:Double,_ extra:Double=0) {print("\(side),\(pass),\(op),\(item),\(value),\(extra)");fflush(stdout)}
        do {
            for i in -1..<3 {
                try ui.resetScroll();try await pause(350);let y=try ui.scrollValue(); let t=now(), tick:UInt64=16_666_667; var posts=[UInt64]()
                for j in 0..<48 { let due=t+UInt64(j)*tick, clock=now();if due>clock {try await Task.sleep(nanoseconds:due-clock)}; posts.append(now());try ui.scrollToFraction(Double(j+1)/120) }
                let end=now();try await pause(220);let next=try ui.scrollValue();guard next>y+0.001 else{throw BenchFailure("queue did not scroll: \(y) -> \(next)")}
                let changed=frames.times(from:posts[0],to:posts.last!);guard changed.count>=3 else{throw BenchFailure("insufficient visible scroll frames: \(changed.count)")}
                let elapsed=seconds(posts.last!-posts[0]);guard elapsed<0.90 else{throw BenchFailure("driver missed input cadence: \(elapsed)s")}
                if i>=0 { output("scrollHz",i,Double(changed.count-1)/seconds(changed.last!-changed.first!),next-y);output("scrollFirstMs",i,seconds(changed[0]-posts[0])*1000);output("scrollInputHz",i,47/elapsed);for (a,b) in zip(changed,changed.dropFirst()){output("scrollGapMs",i,seconds(b-a)*1000)} }; _=end
            }
            try ui.resetScroll(); try await pause(300); try ui.prepareSearch()
            for i in -2..<8 {
                let on=i%2==0;try await pause(330);let t=now();try ui.typeFilter(on);let changed=try await firstFrame(frames,t);try ui.verifyFilter(on);if i>=0 {output(on ? "filterOnMs":"filterOffMs",i,seconds(changed-t)*1000)}
            }
            try ui.resetScroll();try await pause(350);var boxes=try namedBoxes(pid);guard let original=state(boxes[0]),state(boxes[1])==original else{throw BenchFailure("checkbox panes disagree initially")}
            for i in -2..<8 {
                try await pause(375);let expected=(i%2==0) ? !original : original;let t=now();guard AXUIElementPerformAction(boxes[0],kAXPressAction as CFString) == .success else{throw BenchFailure("could not press local Naples checkbox")};let changed=try await firstFrame(frames,t)
                let until=now()+1_500_000_000; while boxes.contains(where:{state($0) != expected}) && now()<until {boxes=try namedBoxes(pid);try await pause(5)}
                guard boxes.allSatisfy({state($0)==expected}) else {throw BenchFailure("local task edit did not commit in both panes")};if i>=0{output("taskEditMs",i,seconds(changed-t)*1000)}
            }
        } catch {try? await frames.stop();throw error}
        try await frames.stop();app.terminate();for _ in 0..<100 {if app.isTerminated{return};try await pause(20)};throw BenchFailure("test window did not close")
    }
    @MainActor static func main() async {
        let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath), prior=NSWorkspace.shared.frontmostApplication
        defer {prior?.activate(options:[])}
        do {print("side,pass,metric,sample,value,scrollDelta");for (pass,sides) in [["appkit","swiftui"],["swiftui","appkit"]].enumerated(){for s in sides{try await measure(s,pass:pass+1,root:root)}}}catch{FileHandle.standardError.write(Data("ERROR: \(error)\n".utf8));prior?.activate(options:[]);exit(1)}
    }
}
