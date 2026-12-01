#!/usr/bin/env bun
import { dirname, join, resolve } from "node:path"

const [entry, output, ...extra] = process.argv.slice(2)
if (!entry || !output || extra.length) {
  console.error("Usage: effect-swiftui-bundle-hot <entry.ts> <bootstrap.js>")
  process.exit(64)
}
const { metafile } = await Bun.build({
  entrypoints: [entry], target: "browser", format: "cjs", packages: "external", metafile: true
})
if (!metafile) throw new Error("Missing Bun build metadata")

// Keep one copy of Effect, the renderer, and its vocabulary alive across module evaluations.
const dependencies = [...new Set(Object.values(metafile.inputs).flatMap(input =>
  input.imports.filter(item => item.external).map(item => item.path)))].sort()
// Resolve the app's packages beside its entry, even when Xcode puts output outside the project.
const vendor = join(dirname(resolve(entry)), ".effect-swiftui-hot-dependencies.ts")
const source = [
  'import "effect-swiftui/runtime"',
  `import { install } from ${JSON.stringify(join(import.meta.dir, "hot-runtime.ts"))}`,
  ...dependencies.map((name, i) => `import * as dep${i} from ${JSON.stringify(name)}`),
  `install({ ${dependencies.map((name, i) => `[${JSON.stringify(name)}]: dep${i}`).join(", ")} })`
].join("\n")
const { outputs } = await Bun.build({
  entrypoints: [vendor], files: { [vendor]: source }, target: "browser", format: "iife", minify: true
})
await Bun.write(output, outputs[0]!)
