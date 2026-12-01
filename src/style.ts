import schema from "../schema/style.schema.json" with { type: "json" }
import type { StyleAlignment, StyleWire } from "./style-wire.js"

// Generic constraints allow extra fields. Check the inferred keys against the
// wire shape at each level, including the object branch of a role-or-palette color.
type KnownFields<T, Shape> = T extends object
  ? { [K in keyof T]: K extends keyof Extract<Shape, object> ? KnownFields<T[K], Extract<Shape, object>[K]> : never }
  : T

/** Names reusable style recipes without widening their values or copying them. */
export function defineStyles<const T extends Record<string, StyleWire>>(recipes: T & KnownFields<T, Record<string, StyleWire>>): T {
  return recipes
}

type BoxKey = "padding" | "fill" | "cornerRadius" | "border"

// An unsupported field is `never`, not just absent: shared recipes must fit too.
export type StyleProps<Key extends keyof StyleWire = never, Axis extends StyleAlignment = never> = {
  style: (Pick<StyleWire, BoxKey | Key> & { alignment?: Axis } & {
    [K in Exclude<keyof StyleWire, BoxKey | Key | "alignment">]?: never
  }) | undefined
}

const hexColor = new RegExp(schema.definitions.HexColor.pattern)

// Reject data JSON.stringify would transform or omit, before it can call toJSON or a getter.
function record(value: unknown, field: (key: string, value: unknown) => boolean, requiredCount?: number): boolean {
  if (typeof value !== "object" || value === null) return false
  const proto = Object.getPrototypeOf(value)
  if (proto !== Object.prototype && proto !== null) return false
  const keys = Reflect.ownKeys(value)
  if (requiredCount !== undefined && keys.length !== requiredCount) return false
  for (const key of keys) {
    const d = Object.getOwnPropertyDescriptor(value, key)
    if (typeof key !== "string" || !d?.enumerable || !("value" in d) || !field(key, d.value)) return false
  }
  return true
}

function dimension(value: unknown): boolean {
  return typeof value === "number" && Number.isFinite(value) && value >= schema.definitions.Dimension.minimum
}

function color(value: unknown): boolean {
  if (typeof value === "string") return schema.definitions.StyleRole.enum.includes(value)
  return record(value, (k, v) => (k === "light" || k === "dark") && typeof v === "string" && hexColor.test(v), 2)
}

function supported(kind: string, key: string, value: unknown): boolean {
  switch (key) {
    case "padding": case "cornerRadius": return dimension(value)
    case "fill": return color(value)
    case "border": return record(value, (k, v) => k === "color" ? color(v) : k === "width" && dimension(v), 2)
    case "spacing": return (kind === "stack" || kind === "row") && dimension(value)
    case "alignment": return kind === "stack" && (value === "leading" || value === "center" || value === "trailing") ||
      kind === "row" && (value === "top" || value === "center" || value === "bottom")
    case "foreground": return kind === "label" && color(value)
    case "textStyle": return kind === "label" && typeof value === "string" && schema.definitions.StyleText.enum.includes(value)
    case "tint": return (kind === "button" || kind === "checkbox" || kind === "slider") && color(value)
    default: return false
  }
}

export function encodeStyle(kind: string, value: unknown): string {
  if (value === undefined) return ""
  if (!record(value, (key, v) => {
    if (!supported(kind, key, v)) throw new TypeError(`SwiftUI: invalid 'style.${key}' on <${kind}>`)
    return true
  })) throw new TypeError(`SwiftUI: 'style' on <${kind}> must be a plain JSON object`)
  return JSON.stringify(value)
}
