import { readFileSync, writeFileSync } from "node:fs"

// Named group, navigation and presentation values from the same pinned SDK inventory as catalog:refresh.
// The offline snapshot is also the public TS contract. Parameterized values (fraction, height, rect(_:), point(x:y:)) are not generated.
const snapshot = 'schema/presentation-controls.json'
// prop: owning builder, SDK type, member kind, how a wire name becomes a SwiftUI value, and the value an omitted prop uses.
const families = {
  formStyle: { kind: 'form', type: 'FormStyle', member: 'swift.type.property' },
  presentationDetents: { kind: 'sheet', type: 'PresentationDetent', member: 'swift.type.property', set: 'PresentationDetent', omitted: '[.large]' },
  // PopoverAttachmentAnchor.point(_:) with a named UnitPoint, or .rect(.bounds). UnitPoint.zero repeats topLeading.
  attachmentAnchor: { kind: 'popover', type: 'UnitPoint', member: 'swift.type.property', skip: ['zero'], extra: { bounds: 'Anchor.Source.bounds' },
    swift: 'PopoverAttachmentAnchor', value: n => n === 'bounds' ? '.rect(.bounds)' : `.point(.${n})`, omitted: '.rect(.bounds)' },
  arrowEdge: { kind: 'popover', type: 'Edge', member: 'swift.enum.case', swift: 'Edge?', omitted: 'nil' },
  // The renderer showed confirmation dialog titles before this prop existed; omission keeps .visible, not SwiftUI's .automatic.
  titleVisibility: { kind: 'confirmationDialog', type: 'Visibility', member: 'swift.enum.case', swift: 'Visibility', omitted: '.visible' }
}
if (process.argv.includes('--refresh')) {
  const rows = ['coverage', 'coverage_overlays'].flatMap(f => JSON.parse(readFileSync(`dist/swiftui-catalog/${f}.json`)))
  const platformsOf = row => (row.platforms ?? []).filter(p => p === 'ios' || p === 'macos').sort().join('+')
  const props = {}
  for (const [key, family] of Object.entries(families)) {
    const members = {}
    for (const row of rows) {
      const [type, name, extra] = row.path.split('.')
      if (type !== family.type || extra || row.kind !== family.member || !/^[a-z][A-Za-z]*$/.test(name) || family.skip?.includes(name)) continue
      if (platformsOf(row)) members[name] = platformsOf(row)
    }
    for (const [name, path] of Object.entries(family.extra ?? {})) {
      const row = rows.find(r => r.path === path && r.kind === 'swift.type.property')
      if (row && platformsOf(row)) members[name] = platformsOf(row)
    }
    if (!Object.keys(members).length) throw Error(`No SDK members for ${family.type}`)
    props[key] = { [family.kind]: Object.fromEntries(Object.keys(members).sort().map(name => [name, members[name]])) }
  }
  writeFileSync(snapshot, JSON.stringify(props, null, 2) + '\n')
}
const fields = Object.entries(JSON.parse(readFileSync(snapshot)))
const cap = key => key[0].toUpperCase() + key.slice(1)
const enums = [], storage = [], kinds = [], setters = [], values = []
for (const [key, owners] of fields) {
  const family = families[key], entries = Object.entries(owners)
  if (!family || entries.length !== 1 || entries[0][0] !== family.kind) throw Error(`Invalid snapshot: ${key}`)
  const [[, members]] = entries, names = Object.keys(members), type = cap(key) + 'Wire'
  // Every generated value is on both package platforms; a platform-only value needs a reviewed fallback first.
  if (!names.length || names.some(n => !/^[a-z][A-Za-z]*$/.test(n) || members[n] !== 'ios+macos')) throw Error(`Invalid snapshot: ${key}`)
  enums.push(`    enum ${type}: String { case ${names.map(n => '`' + n + '`').join(', ')} }`)
  storage.push(`    private(set) var ${key}: ${family.set ? `Set<${type}>` : type}?`)
  kinds.push(`        case .${key}: kind == "${family.kind}"`)
  setters.push(family.set
    ? `        case .${key}:
            // JSON array of distinct names; "" restores the omitted value.
            if wire.isEmpty { ${key} = nil; break }
            guard let names = try? JSONDecoder().decode([String].self, from: Data(wire.utf8)), !names.isEmpty,
                  Set(names).count == names.count else { return false }
            let parsed = names.compactMap(${type}.init(rawValue:))
            guard parsed.count == names.count else { return false }
            ${key} = Set(parsed)`
    : `        case .${key}:
            let parsed = ${type}(rawValue: wire)
            guard wire.isEmpty || parsed != nil else { return false }
            ${key} = parsed`)
  const value = family.value ?? (n => `.${n}`)
  if (family.set) values.push(`    var ${key}Value: Set<${family.set}> {
        guard let ${key} else { return ${family.omitted} }
        return Set(${key}.map { name -> ${family.set} in
            switch name {
${names.map(n => `            case .${n}: ${value(n)}`).join('\n')}
            }
        })
    }`)
  else if (family.swift) values.push(`    var ${key}Value: ${family.swift} {
        switch ${key} {
        case nil: ${family.omitted}
${names.map(n => `        case .${n}: ${value(n)}`).join('\n')}
        }
    }`)
  // A style is a modifier with a distinct type per value; nil leaves the inherited environment style.
  else values.push(`    @MainActor @ViewBuilder func apply${cap(key)}(_ view: some View) -> some View {
        switch ${key} {
        case nil: view
${names.map(n => `        case .${n}: view.${key}(${value(n)})`).join('\n')}
        }
    }`)
}
writeFileSync('Sources/EffectSwiftUI/PresentationControls.swift', `// Generated by scripts/presentation-controls.mjs. Do not edit.
import SwiftUI

struct PresentationControls: Equatable {
    enum Key: String { case ${fields.map(([k]) => k).join(', ')} }
${enums.join('\n')}
${storage.join('\n')}

    static func accepts(_ key: Key, on kind: String) -> Bool {
        switch key {
${kinds.join('\n')}
        }
    }

    mutating func set(_ key: Key, wire: String) -> Bool {
        switch key {
${setters.join('\n')}
        }
        return true
    }

${values.join('\n\n')}
}
`.replaceAll(/ +\n/g, '\n'))
