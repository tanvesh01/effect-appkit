import EffectSwiftUI

@MainActor
private let rowFormat = NativeEventFormat<RecordBatch.Row>.object(
    .field("id", .string, { $0.id }),
    .field("title", .string, { $0.title }),
    .field("done", .bool, { $0.done })
)

@MainActor
let recordFormat = NativeEventFormat<RecordBatch>.object(
    .field("title", .string, { $0.title }),
    .field("tasks", .array(rowFormat), { $0.tasks }),
    .field("revision", .int, { $0.revision })
)
