import { existsSync } from "node:fs"
import { dirname, join } from "node:path"

const [name, output, depfile] = process.argv.slice(2)
const entry = { Workspace: "examples/kestrel/workspace.ts", Pocket: "examples/pocket/pocket.ts" }[name]
if (!entry) throw new Error(`Unknown notebook bundle ${name}`)

const inputs = new Set()
const build = await Bun.build({
  entrypoints: [entry], target: "browser", format: "iife", conditions: ["production"], minify: true,
  plugins: [{ name: "xcode-inputs", setup(builder) {
    // The metafile omits tree-shaken modules. A later edit can make them live.
    builder.onLoad({ filter: /.*/, namespace: "file" }, ({ path }) => { inputs.add(path) })
  } }],
})
if (build.outputs.length !== 1 || build.outputs[0].kind !== "entry-point") {
  throw new Error("Expected a self-contained notebook JavaScript bundle")
}

// New entries in resolution directories can shadow a module or introduce a config.
const root = process.cwd()
const dirs = new Set()
for (const path of inputs) {
  for (let dir = dirname(path); dir !== dirname(dir) && !dirs.has(dir); dir = dirname(dir)) {
    dirs.add(dir)
    for (const file of ["package.json", "tsconfig.json"]) {
      const config = join(dir, file)
      if (existsSync(config)) inputs.add(config)
    }
    if (dir === root) break
  }
}
inputs.add(process.execPath)
const launcher = Bun.which(process.argv0) ?? process.execPath
inputs.add(launcher)
dirs.add(dirname(launcher))
if (existsSync("bunfig.toml")) inputs.add(join(root, "bunfig.toml"))

const escape = path => path.replace(/\$/g, "$$$$").replace(/[ \\#\t]/g, "\\$&")
await Bun.write(depfile, `${escape(output)}: ${[...inputs, ...dirs].map(escape).join(" ")}\n`)
await Bun.write(output, build.outputs[0])
