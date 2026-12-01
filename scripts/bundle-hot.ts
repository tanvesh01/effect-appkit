import { dirname, join } from "node:path"

const [entry, output] = process.argv.slice(2) as [string, string]
const { metafile } = await Bun.build({
  entrypoints: [entry], target: "browser", format: "cjs", packages: "external", metafile: true
})
if (!metafile) throw new Error("Missing Bun build metadata")

// Keep one copy of Effect, the renderer, and its vocabulary alive across module evaluations.
const dependencies = [...new Set(Object.values(metafile.inputs).flatMap(input =>
  input.imports.filter(item => item.external).map(item => item.path)))].sort()
const vendor = join(dirname(output), "dependencies.ts")
await Bun.write(vendor, [
  'import "effect-swiftui/runtime"',
  `import { install } from ${JSON.stringify(join(import.meta.dir, "hot-runtime.ts"))}`,
  ...dependencies.map((name, i) => `import * as dep${i} from ${JSON.stringify(name)}`),
  `install({ ${dependencies.map((name, i) => `[${JSON.stringify(name)}]: dep${i}`).join(", ")} })`
].join("\n"))
const { outputs } = await Bun.build({ entrypoints: [vendor], target: "browser", format: "iife", minify: true })
await Bun.write(output, outputs[0]!)
