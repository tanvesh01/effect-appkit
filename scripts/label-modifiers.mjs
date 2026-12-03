import { readFileSync, writeFileSync } from "node:fs"

// Only same-name, one-argument View modifiers on a read-only label. Declaration order is application order.
// A number without bounds accepts any finite number.
const schemaPath = "schema/style.schema.json"
const schema = JSON.parse(readFileSync(schemaPath, "utf8"))
if (process.argv.includes("--refresh")) {
  // Replace each named value set with the members the pinned SDK inventory (catalog:refresh) lists for its Swift type.
  // Existing members keep their order; new members follow in name order. Values must exist on both platforms.
  const rows = ["coverage", "coverage_overlays"].flatMap(f => JSON.parse(readFileSync(`dist/swiftui-catalog/${f}.json`, "utf8")))
  for (const [name, spec] of Object.entries(schema["x-label-modifiers"])) {
    if (!Object.hasOwn(spec, "cases")) continue
    const members = new Map()
    for (const row of rows) {
      const member = row.path.slice(spec.swift.length + 1)
      // allCases is CaseIterable's collection of values, not a value.
      if (!row.path.startsWith(spec.swift + ".") || !/^[a-z][A-Za-z]*$/.test(member) || member === "allCases" ||
          !["swift.enum.case", "swift.type.property"].includes(row.kind)) continue
      members.set(member, new Set([...(members.get(member) ?? []), ...(row.platforms ?? [])]))
    }
    for (const [member, platforms] of members) {
      if (!platforms.has("ios") || !platforms.has("macos")) throw Error(`${spec.swift}.${member} is not on iOS and macOS`)
    }
    if (!members.size) throw Error(`No SDK members for ${spec.swift}`)
    const names = [...Object.keys(spec.cases).filter(n => members.has(n)), ...[...members.keys()].filter(n => !Object.hasOwn(spec.cases, n)).sort()]
    spec.cases = Object.fromEntries(names.map(n => [n, true]))
  }
  // Rewrite only the x-label-modifiers block, one modifier per line, as the schema is formatted.
  const line = v => v !== null && typeof v === "object"
    ? Object.keys(v).length ? `{ ${Object.entries(v).map(([k, x]) => `${JSON.stringify(k)}: ${line(x)}`).join(", ")} }` : "{}"
    : JSON.stringify(v)
  const block = Object.entries(schema["x-label-modifiers"]).map(([k, v]) => `    ${JSON.stringify(k)}: ${line(v)}`).join(",\n")
  const text = readFileSync(schemaPath, "utf8"), updated = text.replace(/("x-label-modifiers": \{\n)[\s\S]*?(\n  \},)/, `$1${block}$2`)
  if (updated === text && !text.includes(block)) throw Error("x-label-modifiers block not found")
  writeFileSync(schemaPath, updated)
}
const fields = Object.entries(schema["x-label-modifiers"])
const properties = [], setters = [], steps = []
for (const [name, spec] of fields) {
  if (!/^[a-z][A-Za-z]*$/.test(name) || Object.hasOwn(schema["x-node-props"], name)) throw Error(`Invalid label modifier ${name}`)
  const bounds = spec.number, numeric = bounds !== undefined
  const named = Object.hasOwn(spec, "cases")
  if (named ? Object.keys(spec).length !== 2 || !/^[A-Z]\w*(\.[A-Z]\w*)*$/.test(spec.swift) ||
    !Object.keys(spec.cases).length || Object.entries(spec.cases).some(([k,v]) => !/^[a-z][A-Za-z]*$/.test(k) || v !== true)
    : Object.keys(spec).length !== 1 || (numeric
    ? Object.keys(bounds).some(k => !["minimum", "maximum"].includes(k)) ||
      (bounds.minimum !== undefined && !Number.isFinite(bounds.minimum)) ||
      (bounds.maximum !== undefined && (!Number.isFinite(bounds.maximum) || bounds.maximum < (bounds.minimum ?? -Infinity)))
    : spec.boolean !== true)) throw Error(`Unsupported label modifier signature: ${name}`)
  properties.push(`    private(set) var ${name}: ${named ? spec.swift : numeric ? "CGFloat" : "Bool"}?`)
  steps.push(`        if let ${name} { result = AnyView(result.${name}(${name})) }`)
  if (named) {
    const cases = Object.keys(spec.cases).map(k => `            case "${k}": ${name} = .${k}`).join("\n")
    setters.push(`        case .${name}:\n            switch wire {\n            case "": ${name} = nil\n${cases}\n            default: return false\n            }`)
    continue
  }
  const parse = numeric ? "Double(wire).map { CGFloat($0) }" : "Bool(wire)"
  const valid = numeric ? `parsed.map({ $0.isFinite${bounds.minimum === undefined ? "" : ` && $0 >= ${bounds.minimum}`}${bounds.maximum === undefined ? "" : ` && $0 <= ${bounds.maximum}`} }) == true` : "parsed != nil"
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
        // Only the label is erased, not its owning control. Avoid a conditional view type for each combination.
        var result = AnyView(view)
${steps.join("\n")}
        return result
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
