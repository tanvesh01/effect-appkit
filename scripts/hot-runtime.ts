import { isComponent } from "@effect/ui/Component"
import * as adapter from "effect-swiftui"

type Exports = Record<string, unknown>
type Load = (require: (name: string) => unknown, module: { exports: Exports }) => void
type Swap = (first: Exports, next: Exports, names: string[]) => boolean
const swapKey = Symbol.for("@effect/ui/hot/swap")

export function install(dependencies: Exports) {
  const host = globalThis as typeof globalThis & {
    __suHot: true
    __suLog: (message: string) => void
    __suReload: (load: Load) => void
    [swapKey]?: Swap
  }
  const log = host.__suLog
  const reset = (reason: string) => log(`Hot reload needs a reset: ${reason}. Restart demo:watch to apply this edit.`)
  let first: { components: Exports; props: string | undefined } | undefined
  host.__suHot = true
  host.__suReload = load => {
    let mount: { root: unknown; props: string | undefined; run: () => void } | undefined
    // Evaluate definitions without calling start again: start would close the live mount.
    const start = (...[root, props]: Parameters<typeof adapter.start>) => {
      if (mount) throw new Error("Expected one top-level start call")
      mount = { root, props: JSON.stringify(props), run: () => adapter.start(root, props) }
    }
    const module = { exports: {} as Exports }
    try {
      const require = (name: string) => {
        if (name === "effect-swiftui") return { ...adapter, start }
        if (!Object.hasOwn(dependencies, name)) throw new Error(`New package import ${name}; restart demo:watch`)
        return dependencies[name]
      }
      load(require, module)
      if (!mount) throw new Error("Expected one top-level start call")
      const { root, props, run } = mount
      const components: Exports = Object.fromEntries(Object.entries(module.exports)
        .filter(([, value]) => value !== root && isComponent(value)))
      components.$root = root
      if (!first) {
        run()
        first = { components, props }
        log("Hot reload ready")
        return
      }
      const names = Object.keys(first.components)
      if (first.props !== props) return reset("root props changed")
      if (names.length !== Object.keys(components).length || names.some(name => !Object.hasOwn(components, name))) {
        return reset("component exports changed")
      }
      if (!host[swapKey]?.(first.components, components, names)) {
        return reset("Effect UI could not reuse the mounted components or their state")
      }
      log("Hot reload applied")
    } catch (error) {
      log(`Hot reload skipped: ${String(error)}`)
    }
  }
}
