import schema from "../schema/style.schema.json" with { type: "json" }
import type { StyleAlignment, StyleInsets, StyleWire } from "./style-wire.js"

// Generic constraints allow extra fields. Check the inferred keys against the
// wire shape at each level, including the object branch of a role-or-palette color.
type KnownFields<T, Shape> = T extends object
  ? { [K in keyof T]: K extends keyof Extract<Shape, object> ? KnownFields<T[K], Extract<Shape, object>[K]> : never }
  : T

/** Names reusable style recipes without widening their values or copying them. */
export function defineStyles<const T extends Record<string, StyleWire>>(recipes: T & KnownFields<T, Record<string, StyleWire>>): T {
  return recipes
}

// Every built-in accepts the box fields and the value modifiers applied to its whole box.
const scopes = schema["x-style-controls"]
type Scopes = typeof scopes
type BoxKey = Exclude<keyof StyleWire, keyof Scopes | "alignment">
type AllowedKey<Kind extends string> = BoxKey | { [K in keyof Scopes]: Kind extends keyof Scopes[K] ? K : never }[keyof Scopes]

// An unsupported field is `never`, not just absent: shared recipes must fit too.
export type StyleProps<Kind extends string, Axis extends StyleAlignment = never> = {
  style: (Pick<StyleWire, AllowedKey<Kind>> & { alignment?: Axis } & {
    [K in Exclude<keyof StyleWire, AllowedKey<Kind> | "alignment">]?: never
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

type NumberRule = { type: "number"; minimum?: number; exclusiveMinimum?: number; maximum?: number; exclusiveMaximum?: number }

function number(rule: NumberRule, value: unknown): boolean {
  const { minimum = -Infinity, exclusiveMinimum = -Infinity, maximum = Infinity, exclusiveMaximum = Infinity } = rule
  return typeof value === "number" && Number.isFinite(value) &&
    value >= minimum && value > exclusiveMinimum && value <= maximum && value < exclusiveMaximum
}

const dimension = (value: unknown) => number(schema.definitions.Dimension as NumberRule, value)

// Bounds for a top-level numeric field, read from the schema directly or through its $ref.
type SchemaNode = { $ref?: string; type?: string }
const properties: Record<string, SchemaNode> = schema.properties
const definitions = schema.definitions as Record<string, SchemaNode>
function numberRule(key: string): NumberRule | undefined {
  if (!Object.hasOwn(properties, key)) return undefined
  const { $ref } = properties[key], rule = $ref === undefined ? properties[key] : definitions[$ref.slice("#/definitions/".length)]
  return rule.type === "number" ? rule as NumberRule : undefined
}

const insetEdges = Object.keys(schema.definitions.StyleInsets.properties)
// StyleInsets: each edge is a Dimension and a missing edge is 0. Shared by style.padding and resizable.capInsets.
export function insets(value: unknown): boolean {
  return record(value, (k, v) => insetEdges.includes(k) && dimension(v))
}

export function color(value: unknown): boolean {
  if (typeof value === "string") return schema.definitions.StyleRole.enum.includes(value)
  return record(value, (k, v) => (k === "light" || k === "dark") && typeof v === "string" && hexColor.test(v), 2)
}

// RoundedRectangle(cornerSize:style:): exactly a width and a height, each with the cornerRadius bounds.
export function cornerSize(value: unknown): boolean {
  return record(value, (k, v) => (k === "width" || k === "height") && number(numberRule("cornerRadius")!, v), 2)
}

// Both shape stroke props accept the same StrokeStyle fields. Reject fields that JSON would omit or coerce.
export function shapeStroke(value: unknown): boolean {
  return record(value, (k, v) => {
    switch (k) {
      case "color": return color(v)
      case "lineWidth": return typeof v === "number" && Number.isFinite(v) && v > 0
      case "lineCap": case "lineJoin": return typeof v === "string" && Object.hasOwn(schema["x-shape-stroke"][k], v)
      case "miterLimit": return typeof v === "number" && Number.isFinite(v) && v >= 0
      case "dashPhase": return typeof v === "number" && Number.isFinite(v)
      case "dash":
        if (!Array.isArray(v) || Object.getPrototypeOf(v) !== Array.prototype || Reflect.ownKeys(v).length !== v.length + 1) return false
        for (let i = 0; i < v.length; i++) {
          const d = Object.getOwnPropertyDescriptor(v, i)
          if (!d?.enumerable || typeof d.value !== "number" || !Number.isFinite(d.value) || d.value < 0) return false
        }
        return true
      default: return false
    }
  }) && Object.hasOwn(value as object, "color") && Object.hasOwn(value as object, "lineWidth")
}

// aspectRatio has no inert value, so adding or removing it changes the view type and remounts the view.
// It is limited to stateless, childless views: never editors, controls or containers.
const contentModes: unknown[] = schema.definitions.StyleContentMode.enum
const aspectRatioRule = schema.definitions.StyleAspectRatio.properties.ratio as NumberRule

function supported(kind: string, key: string, value: unknown): boolean {
  if (Object.hasOwn(scopes, key) && !Object.hasOwn(scopes[key as keyof Scopes], kind)) return false
  switch (key) {
    case "editorBackgroundHidden": return typeof value === "boolean"
    case "maxWidth": case "maxHeight": return value === "fill" || dimension(value)
    case "padding": return dimension(value) || insets(value)
    case "clipped": return record(value, (k, v) => k === "antialiased" && typeof v === "boolean")
    case "fixedSize": return typeof value === "boolean" ||
      record(value, (k, v) => (k === "horizontal" || k === "vertical") && typeof v === "boolean", 2)
    // "fit" | "fill" is scaledToFit() | scaledToFill(); the object is aspectRatio(_:contentMode:) with an optional ratio.
    case "aspectRatio": return (contentModes.includes(value as string) || record(value, (k, v) =>
      k === "contentMode" ? contentModes.includes(v as string) : k === "ratio" && number(aspectRatioRule, v)) &&
      Object.hasOwn(value as object, "contentMode"))
    case "fill": return color(value)
    case "linearGradient": return record(value, (key, v) => {
      if (key === "startPoint" || key === "endPoint") return typeof v === "string" && schema.definitions.StyleAlignment.enum.includes(v)
      if (key !== "stops" || !Array.isArray(v) || Object.getPrototypeOf(v) !== Array.prototype ||
        v.length < 2 || Reflect.ownKeys(v).length !== v.length + 1) return false
      let previous = 0
      for (let i = 0; i < v.length; i++) {
        const item = Object.getOwnPropertyDescriptor(v, i)
        if (!item?.enumerable || !record(item.value, (k, n) => k === "color" ? color(n) :
          k === "location" && number(schema.definitions.Fraction as NumberRule, n) && Number(n) >= previous, 2)) return false
        previous = item.value.location
      }
      return true
    }, 3)
    case "border": return record(value, (k, v) => k === "color" ? color(v) : k === "width" && dimension(v), 2)
    case "blur": return record(value, (k, v) => k === "radius" ? dimension(v) : k === "opaque" && typeof v === "boolean") &&
      Object.hasOwn(value as object, "radius")
    case "spacing": return dimension(value)
    case "gridCellColumns": return Number.isSafeInteger(value) && Number(value) > 0
    case "alignment":
      if (kind === "stack") return value === "leading" || value === "center" || value === "trailing"
      if (kind === "row") return value === "top" || value === "center" || value === "bottom"
      if (kind !== "zStack") return false
      // A ZStack aligns its children in two dimensions, like a frame aligns its content.
    case "frameAlignment": return typeof value === "string" && schema.definitions.StyleAlignment.enum.includes(value)
    case "foreground": case "tint": return color(value)
    case "textStyle": return typeof value === "string" && schema.definitions.StyleText.enum.includes(value)
    // Sizes and value modifiers apply to every built-in; their bounds come only from the schema.
    default: {
      const rule = numberRule(key)
      return rule !== undefined && number(rule, value)
    }
  }
}

// SwiftUI's inlinable View.frame(minWidth:...) treats a missing ideal as the minimum and a missing
// maximum as the ideal, and only logs "Contradictory frame constraints specified." Reject instead.
function nondecreasing(style: StyleWire, axis: "Width" | "Height"): boolean {
  const limit = style[`max${axis}`]
  const min = style[`min${axis}`] ?? -Infinity, ideal = style[`ideal${axis}`] ?? min
  const max = limit === "fill" ? Infinity : limit ?? ideal
  return min <= ideal && ideal <= max
}

export function encodeStyle(kind: string, value: unknown): string {
  if (value === undefined) return ""
  if (!record(value, (key, v) => {
    if (!supported(kind, key, v)) throw new TypeError(`SwiftUI: invalid 'style.${key}' on <${kind}>`)
    return true
  })) throw new TypeError(`SwiftUI: 'style' on <${kind}> must be a plain JSON object`)
  for (const axis of ["Width", "Height"] as const) {
    if (!nondecreasing(value as StyleWire, axis)) {
      throw new TypeError(`SwiftUI: 'style' on <${kind}> needs min${axis} <= ideal${axis} <= max${axis}`)
    }
  }
  return JSON.stringify(value)
}

/**
 * Image.resizable(capInsets:resizingMode:). Omitted fields take Apple's defaults: zero insets and stretch.
 * Undefined leaves the image unmodified.
 */
export type ImageResizable = { readonly capInsets?: StyleInsets; readonly resizingMode?: "stretch" | "tile" }

export function encodeResizable(value: unknown): string {
  if (value === undefined) return ""
  // Apple documents no inset range; the edges take the StyleInsets rule (finite, >= 0) shared with padding.
  if (!record(value, (key, field) => key === "resizingMode" ? field === "stretch" || field === "tile" :
    key === "capInsets" && insets(field))) {
    throw new TypeError("SwiftUI: 'resizable' must be { capInsets?: { top?, leading?, bottom?, trailing? } (finite, >= 0), resizingMode?: \"stretch\" | \"tile\" }")
  }
  return JSON.stringify(value)
}
