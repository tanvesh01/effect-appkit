import EffectSwiftUI

@MainActor let pickerFormat = NativeEventFormat<PickerEvent>.object(.field("step", .int, { $0.step }))

@MainActor let selectionEditFormat = NativeEventFormat<SelectionEdit>.object(
    .field("document", .object(
        .field("id", .string, { $0.id }), .field("revision", .int, { $0.revision })
    ), { $0.document }),
    .field("selection", .object(
        .field("anchor", .int, { $0.anchor }), .field("head", .int, { $0.head })
    ), { $0.selection }),
    .field("replacement", .string, { $0.replacement })
)
