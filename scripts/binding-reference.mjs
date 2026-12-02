import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { API, SignatureKind, TypeFlags } from 'typescript/unstable/sync'

// Resolve mapped types and overloads exactly as an app importing Elements would.
const api = new API()
try {
  const config = resolve('tsconfig.json')
  const project = api.updateSnapshot({ openProjects: [config] }).getProject(config)
  const { checker, program } = project
  const file = program.getSourceFile(resolve('src/swiftui.ts'))
  const elements = checker.getExportsOfModule(checker.getSymbolAtLocation(file)).find(s => s.name === 'Elements')
  const property = (type, name) => checker.getTypeOfSymbol(checker.getPropertyOfType(type, name))
  const tags = property(checker.getDeclaredTypeOfSymbol(elements), 'Tags')
  const members = type => checker.getPropertiesOfType(type).map(s => s.name).sort()
  const rows = ['---', 'title: Built-in binding reference', 'description: Look up the props and events on each Effect SwiftUI builder.', '---', '',
    'Use `.prop(name, value)` to supply a property and `.on(name, handler)` to handle an event. The event type below is the payload sent to the handler. `undefined` as an event payload means no value is sent.', '',
    'These builders target macOS 14+ and iOS 17+. Dynamic table columns need macOS 14.4+ or iOS 17.4+. See [Controls and custom views](../guides/swiftui-controls.mdx) for native behavior, style options, and restrictions.', '']
  const row = (kind, name, value) => rows.push(`| ${kind} | \`${name}\` | \`${value.replaceAll('|', '\\|')}\` |`)
  for (const tag of members(tags)) {
    const builder = property(tags, tag)
    rows.push(`## h.${tag}`, '')
    const props = new Map()
    for (const signature of checker.getSignaturesOfType(property(builder, 'prop'), SignatureKind.Call)) {
      const parameter = checker.getParameterType(signature, 0)
      const keys = checker.getBaseConstraintOfType(parameter) ?? parameter
      const value = checker.getParameterType(signature, 1)
      for (const key of keys.isUnionType() ? keys.getTypes() : [keys]) {
        if (key.flags & TypeFlags.Never) continue
        if (!key.isStringLiteralType()) throw Error(`Cannot enumerate h.${tag} prop names`)
        const type = value.isIndexedAccessType() ? property(value.getObjectType(), key.value) : value
        props.set(key.value, key.value === 'style' ? 'style object | undefined' : checker.typeToString(type, file, 1 /* NoTruncation */))
      }
    }
    const handlers = checker.getNonNullableType(property(builder, '~Handlers'))
    if (props.size || members(handlers).length) {
      rows.push('| Binding | Name | Value or payload |', '| --- | --- | --- |')
      for (const key of [...props.keys()].sort()) row('Prop', key, props.get(key))
      for (const event of members(handlers)) row('Event', event, checker.typeToString(property(handlers, event), file))
    } else rows.push('No properties or events.')
    rows.push('')
  }
  const path = 'docs/docs/components/bindings.mdx'
  const content = rows.join('\n')
  if (process.argv.includes('--check')) {
    if (readFileSync(path, 'utf8') !== content) throw Error(`Stale ${path}. Run bun run generate:reference.`)
  } else writeFileSync(path, content)
} finally {
  api.close()
}
