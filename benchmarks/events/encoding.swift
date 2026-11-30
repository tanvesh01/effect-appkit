import SwiftUI
import JavaScriptCore

@main enum EncodingProbe {
    @MainActor static func main() throws {
        let args = CommandLine.arguments, samples = Int(args[3])!, warmup = Int(args[4])!
        var emit: ((RecordBatch) -> Void)?
        let registration = NativeViewRegistration(name: "Batch") { (_: Bool, send: @escaping @MainActor (RecordBatch) -> Void) in
            emit = send
            return EmptyView()
        }
        var json = "", elapsed: UInt64 = 0, count = 0
        #if NATIVE_EVENT_FORMAT
        let context = JSContext()!
        #endif
        let build = try registration.decode(Data("true".utf8)) { encode in
            let start = DispatchTime.now().uptimeNanoseconds
            #if NATIVE_EVENT_FORMAT
            guard case .json(let output) = try encode(context) else { fatalError("Expected JSON transport") }
            #else
            let output = try encode()
            #endif
            elapsed = DispatchTime.now().uptimeNanoseconds - start
            json = output
            count += 1
        }
        _ = build([])
        guard let emit else { fatalError("Missing registered emitter") }
        let decoder = JSONDecoder()
        for i in 0..<(warmup + samples) {
            let event = RecordBatch(title: "Travel notebook", tasks: RecordBatch.rows, revision: i)
            emit(event)
            let decoded = try decoder.decode(RecordBatch.self, from: Data(json.utf8))
            precondition(count == i + 1 && decoded == event, "Wrong payload at event \(i)")
            if i >= warmup { print("encode,\(i - warmup),1,\(elapsed),\(json.utf8.count)") }
        }
    }
}
