import EffectSwiftUI
import SwiftUI

struct PresetProps: Decodable { let selected: Int }
struct PresetEvent: Encodable { let step: Int }

@MainActor
let presetPicker = NativeViewRegistration(name: "PresetPicker") {
    (props: PresetProps, emit: @escaping @MainActor (PresetEvent) -> Void) in
    Picker("Step size", selection: Binding(get: { props.selected }, set: { emit(PresetEvent(step: $0)) })) {
        ForEach([1, 5, 10], id: \.self) { step in Text("\(step)").tag(step) }
    }
    .pickerStyle(.segmented)
    .frame(width: 220)
}
