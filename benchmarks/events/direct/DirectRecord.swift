import JavaScriptCore
@testable import EffectSwiftUI

// Property names belong to the schema; no event, string value, row or array is cached.
private enum Field {
    static let title = JSStringCreateWithUTF8CString("title")!, tasks = JSStringCreateWithUTF8CString("tasks")!
    static let revision = JSStringCreateWithUTF8CString("revision")!, id = JSStringCreateWithUTF8CString("id")!
    static let done = JSStringCreateWithUTF8CString("done")!
}

@MainActor let handWrittenFormat = NativeEventFormat<RecordBatch> { ctx, batch in batch.makeObject(in: ctx) }

extension RecordBatch {
    fileprivate func makeObject(in ctx: JSContextRef) -> JSValueRef {
        let root = JSObjectMake(ctx, nil, nil)!
        JSValueProtect(ctx, root)
        defer { JSValueUnprotect(ctx, root) }
        var exception: JSValueRef?
        func set(_ object: JSObjectRef, _ key: JSStringRef, _ value: JSValueRef) {
            JSObjectSetProperty(ctx, object, key, value, 0, &exception)
        }
        func string(_ value: String) -> JSValueRef {
            let text = JSStringCreateWithCFString(value as CFString)!
            defer { JSStringRelease(text) }
            return JSValueMakeString(ctx, text)
        }
        set(root, Field.title, string(title))
        set(root, Field.revision, JSValueMakeNumber(ctx, Double(revision)))
        let array = JSObjectMakeArray(ctx, 0, nil, &exception)!
        set(root, Field.tasks, array)
        for (index, task) in tasks.enumerated() {
            let row = JSObjectMake(ctx, nil, nil)!
            JSObjectSetPropertyAtIndex(ctx, array, UInt32(index), row, &exception)
            set(row, Field.id, string(task.id))
            set(row, Field.title, string(task.title))
            set(row, Field.done, JSValueMakeBoolean(ctx, task.done))
        }
        precondition(exception == nil, "Could not build JS snapshot")
        return root
    }
}
