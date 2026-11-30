import EffectSwiftUI

@MainActor let pickerFormat = NativeEventFormat<PickerEvent>.object(.field("step", .int, { $0.step }))

struct SelectionEdit: Encodable {
    struct Document: Encodable { let id: String; let revision: Int }
    struct Selection: Encodable { let anchor, head: Int }
    let document: Document
    let selection: Selection
    let replacement: String

    init(revision: Int) {
        document = Document(id: "trip-notes", revision: revision)
        selection = Selection(anchor: 12, head: 12 + revision)
        replacement = "東京行き 🚄"
    }
}

@MainActor let selectionEditFormat = NativeEventFormat<SelectionEdit>.object(
    .field("document", .object(
        .field("id", .string, { $0.id }), .field("revision", .int, { $0.revision })
    ), { $0.document }),
    .field("selection", .object(
        .field("anchor", .int, { $0.anchor }), .field("head", .int, { $0.head })
    ), { $0.selection }),
    .field("replacement", .string, { $0.replacement })
)
