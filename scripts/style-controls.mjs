import { readFileSync, writeFileSync } from "node:fs"

const schema = JSON.parse(readFileSync("schema/style.schema.json", "utf8"))
const identifier = /^[a-z][A-Za-z]*$/
// Each map names, for one field or node prop, the built-in kinds that accept it. A node prop with enumerated values
// maps every kind to the same { value: true } set instead of true; the empty string clears it and is never listed.
const values = []
function sets(map, isField, enumerated) {
  return Object.entries(map).map(([field, controls]) => {
    const names = Object.keys(controls)
    const cases = enumerated && typeof controls[names[0]] === "object" ? Object.keys(controls[names[0]]) : undefined
    if (!isField(field) || !names.length || names.some(k => cases
      ? Object.keys(controls[k]).join() !== cases.join() || Object.values(controls[k]).some(v => v !== true)
      : controls[k] !== true) || cases && (!cases.length || cases.some(c => !identifier.test(c)))) {
      throw new Error(`Invalid control list for ${field}`)
    }
    if (cases) {
      const type = `${field[0].toUpperCase()}${field.slice(1)}NodeValue`
      // Quote the identifiers; valid wire values include Swift keywords like `return` and `continue`.
      const identifiers = cases.map(name => `\`${name}\``)
      values.push(`enum ${type}: String, CaseIterable {\n    case ${identifiers.join(", ")}\n}`)
    }
    return `    static let ${field}: Set<String> = [${names.map(k => JSON.stringify(k)).join(", ")}]`
  })
}
const style = sets(schema["x-style-controls"], field => Object.hasOwn(schema.properties, field), false)
// Node props are bridge props, not style fields, so they must not collide with one.
const node = sets(schema["x-node-props"], field => identifier.test(field) && !Object.hasOwn(schema.properties, field), true)
const fields = sets({ kinds: schema["x-single-line-fields"].kinds }, () => true, false)
const labels = sets({ kinds: schema["x-text-label-kinds"] }, () => true, false)
const containers = Object.entries(schema["x-containers"]).map(([kind, acceptsText]) => {
  if (!identifier.test(kind) || typeof acceptsText !== "boolean") throw Error(`Invalid container: ${kind}`)
  return JSON.stringify(kind)
})
// StrokeStyle's CoreGraphics line cap and join: each wire name is the Swift case name.
const strokes = Object.entries(schema["x-shape-stroke"]).map(([field, cases]) => {
  const names = Object.keys(cases), type = `ShapeStroke${field[0].toUpperCase()}${field.slice(1)}`
  const native = { lineCap: "CGLineCap", lineJoin: "CGLineJoin" }[field]
  if (!native || !names.length || names.some(n => !identifier.test(n) || cases[n] !== true)) throw Error(`Invalid stroke field: ${field}`)
  return `enum ${type}: String, Decodable {\n    case ${names.map(n => `\`${n}\``).join(", ")}\n    var native: ${native} {\n        switch self {\n` +
    names.map(n => `        case .${n}: .${n}`).join("\n") + `\n        }\n    }\n}`
})
writeFileSync("Sources/EffectSwiftUI/StyleControls.swift",
  `// Generated from schema/style.schema.json by scripts/style-controls.mjs.\nimport CoreGraphics\n\nenum StyleControls {\n${style.join("\n")}\n}\n\n` +
  `enum NodePropControls {\n${node.join("\n")}\n}\n` + values.map(v => `\n${v}\n`).join("") +
  `\nenum SingleLineFields {\n${fields.join("\n")}\n}\n\nenum TextLabelControls {\n${labels.join("\n")}\n}\n` +
  `\nenum NativeContainers {\n    static let kinds: Set<String> = [${containers.join(", ")}]\n}\n` + strokes.map(v => `\n${v}\n`).join(""))
