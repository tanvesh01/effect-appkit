import { readFileSync, writeFileSync } from "node:fs"

// Extract nullary values of stock SwiftUI control families from the same pinned SDK inventory as catalog:refresh.
// Each offline snapshot is also the public TS contract for one node kind. Never infer a closure or a parameterized API.
const controls = [
  { kind: 'button', type: 'ButtonControls', snapshot: 'schema/button-controls.json',
    families: { buttonStyle: 'PrimitiveButtonStyle', controlSize: 'ControlSize', buttonBorderShape: 'ButtonBorderShape', buttonRepeatBehavior: 'ButtonRepeatBehavior', buttonSizing: 'ButtonSizing', role: 'ButtonRole' } },
  // View.labelStyle(_:) with the LabelStyle static members (macOS 11, iOS 14).
  { kind: 'symbolLabel', type: 'SymbolLabelControls', snapshot: 'schema/symbol-label-controls.json', families: { labelStyle: 'LabelStyle' } }
]
const refresh = process.argv.includes('--refresh')
const rows = refresh ? ['coverage', 'coverage_overlays'].flatMap(f => JSON.parse(readFileSync(`dist/swiftui-catalog/${f}.json`))) : []
const fallbacks = {glass: 'bordered', glassProminent: 'borderedProminent'}
function available26(code, fallback) {
  return `\n            #if compiler(>=6.2)\n            if #available(macOS 26, iOS 26, *) { ${code} } else { ${fallback} }\n            #else\n            ${fallback}\n            #endif`
}
function platform(platforms, code, fallback) {
  if (platforms === 'ios+macos') return code
  if (!['ios', 'macos'].includes(platforms)) throw Error(`Unknown availability: ${platforms}`)
  return `\n            #if os(${platforms === 'macos' ? 'macOS' : 'iOS'})\n            ${code}\n            #else\n            ${fallback}\n            #endif`
}
const cap = key => key[0].toUpperCase() + key.slice(1)

for (const { kind, type: struct, snapshot, families } of controls) {
  if (refresh) {
    const props = {}
    for (const [key, family] of Object.entries(families)) {
      const members = new Map()
      for (const row of rows) {
        const [type, name, extra] = row.path.split('.')
        if (type !== family || extra || !/^[a-z][A-Za-z]*$/.test(name) || row.kind !== (type === 'ControlSize' ? 'swift.enum.case' : 'swift.type.property')) continue
        const platforms = (row.platforms ?? []).filter(p => p === 'ios' || p === 'macos')
        if (platforms.length) members.set(name, [...new Set([...(members.get(name) ?? []), ...platforms])].sort())
      }
      if (!members.size) throw Error(`No SDK members for ${family}`)
      props[key] = {[kind]: Object.fromEntries([...members.keys()].sort().map(name => [name, members.get(name).join('+')]))}
    }
    writeFileSync(snapshot, JSON.stringify(props, null, 2) + '\n')
  }
  const fields = Object.entries(JSON.parse(readFileSync(snapshot)))
  const enums = [], storage = [], setters = [], modifiers = [], steps = []
  for (const [key, entry] of fields) {
    const values = entry[kind], type = cap(key) + 'Wire', names = Object.keys(values ?? {})
    if (!Object.hasOwn(families, key) || Object.keys(entry).length !== 1 || !names.length || names.some(n => !/^[a-z][A-Za-z]*$/.test(n))) throw Error(`Invalid snapshot: ${snapshot} ${key}`)
    enums.push(`    enum ${type}: String { case ${names.map(n => '`'+n+'`').join(', ')} }`)
    storage.push(`    private(set) var ${key}: ${key === 'role' ? 'ButtonRole' : type}?`)
    const checks = ['macos', 'ios'].map(p => {
      const restricted = names.filter(n => values[n] === p)
      if (!restricted.length) return ''
      return `\n            #if !os(${p === 'macos' ? 'macOS' : 'iOS'})\n            if ${restricted.map(n => `parsed == .${n}`).join(' || ')} { return false }\n            #endif`
    }).join('')
    let assign = `${checks}\n            ${key} = parsed`
    if (key === 'buttonSizing') assign = `
            #if compiler(>=6.2)
            if #unavailable(macOS 26, iOS 26), parsed != nil { return false }
            #else
            guard parsed == nil else { return false }
            #endif
            buttonSizing = parsed`
    if (key === 'role') assign = `\n            switch parsed {\n            case nil: role = nil\n${names.map(n => `            case .${n}: ${['close','confirm'].includes(n) ? available26(`role = .${n}`, 'return false') : `role = .${n}`}`).join('\n')}\n            }`
    setters.push(`        case .${key}:\n            let parsed = ${type}(rawValue: wire)\n            guard wire.isEmpty || parsed != nil else { return false }${assign}`)
    if (key === 'role') continue
    const apply = n => key === 'buttonSizing' ? available26(`view.buttonSizing(.${n})`, 'view') : `view.${key}(.${n})`
    modifiers.push(`    @MainActor @ViewBuilder private func apply${cap(key)}(_ view: some View) -> some View {\n        switch ${key} {\n        case nil: view\n${names.map(n => `        case .${n}: ${platform(values[n], key === 'buttonStyle' && fallbacks[n] ? available26(apply(n), apply(fallbacks[n])) : apply(n), 'view')}`).join('\n')}\n        }\n    }`)
    steps.push(`apply${cap(key)}`)
  }
  writeFileSync(`Sources/EffectSwiftUI/${struct}.swift`, `// Generated by scripts/node-controls.mjs. Do not edit.
import SwiftUI

struct ${struct}: ViewModifier, Equatable {
    enum Key: String { case ${fields.map(([k]) => k).join(', ')} }
${enums.join('\n')}
${storage.join('\n')}

    mutating func set(_ key: Key, wire: String) -> Bool {
        switch key {
${setters.join('\n')}
        }
        return true
    }

${modifiers.join('\n\n')}

    func body(content: Content) -> some View {
        ${steps.reduce((view, f) => `${f}(${view})`, 'content')}
    }
}
`.replaceAll(/ +\n/g, '\n'))
}
