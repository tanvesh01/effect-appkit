import { readFileSync, writeFileSync } from "node:fs"

// Only same-name, one-argument View modifiers on a read-only label. Declaration order is application order.
const schema = JSON.parse(readFileSync("schema/style.schema.json", "utf8"))
const fields = Object.entries(schema["x-label-modifiers"])
const properties = [], setters = [], steps = []
for (const [name, spec] of fields) {
  if (!/^[a-z][A-Za-z]*$/.test(name) || Object.hasOwn(schema["x-node-props"], name)) throw Error(`Invalid label modifier ${name}`)
  const bounds = spec.number, numeric = bounds !== undefined
  const named = Object.hasOwn(spec, "cases")
  if (named ? Object.keys(spec).length !== 2 || !/^[A-Z]\w*(\.[A-Z]\w*)*$/.test(spec.swift) ||
    !Object.keys(spec.cases).length || Object.entries(spec.cases).some(([k,v]) => !/^[a-z][A-Za-z]*$/.test(k) || v !== true)
    : Object.keys(spec).length !== 1 || (numeric
    ? !Number.isFinite(bounds.minimum) || Object.keys(bounds).some(k => !["minimum", "maximum"].includes(k)) ||
      (bounds.maximum !== undefined && (!Number.isFinite(bounds.maximum) || bounds.maximum < bounds.minimum))
    : spec.boolean !== true)) throw Error(`Unsupported label modifier signature: ${name}`)
  properties.push(`    private(set) var ${name}: ${named ? spec.swift : numeric ? "CGFloat" : "Bool"}?`)
  steps.push(`            .applying(${name}) { $0.${name}($1) }`)
  if (named) {
    const cases = Object.keys(spec.cases).map(k => `            case "${k}": ${name} = .${k}`).join("\n")
    setters.push(`        case .${name}:\n            switch wire {\n            case "": ${name} = nil\n${cases}\n            default: return false\n            }`)
    continue
  }
  const parse = numeric ? "Double(wire).map { CGFloat($0) }" : "Bool(wire)"
  const valid = numeric ? `parsed.map({ $0.isFinite && $0 >= ${bounds.minimum}${bounds.maximum === undefined ? "" : ` && $0 <= ${bounds.maximum}`} }) == true` : "parsed != nil"
  setters.push(`        case .${name}:\n            let parsed = ${parse}\n            guard wire.isEmpty || ${valid} else { return false }\n            ${name} = parsed`)
}
writeFileSync("Sources/EffectSwiftUI/LabelModifiers.swift", `// Generated from schema/style.schema.json by scripts/label-modifiers.mjs.
import SwiftUI

struct LabelModifiers: Equatable {
    enum Key: String { case ${fields.map(([name]) => name).join(", ")} }
${properties.join("\n")}

    mutating func set(_ key: Key, wire: String) -> Bool {
        switch key {
${setters.join("\n")}
        }
        return true
    }

    @MainActor func apply(to view: some View) -> some View {
        view
${steps.join("\n")}
    }
}

private extension View {
    @ViewBuilder func applying<T, Modified: View>(_ value: T?, _ modify: (Self, T) -> Modified) -> some View {
        if let value { modify(self, value) } else { self }
    }
}

extension StyleText {
    var font: Font {
        switch self {
${schema.definitions.StyleText.enum.map(name => `        case .${name}: .${name}`).join("\n")}
        }
    }
}
`)
