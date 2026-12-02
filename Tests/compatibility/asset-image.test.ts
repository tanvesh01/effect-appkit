import { expect, test } from "bun:test"
import { makeHost, mount, type Bridge, type Elements, type NativeNode } from "effect-swiftui"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Scope from "effect/Scope"
import { AssetFixture } from "../asset-image/component.js"

function sources(h: Elements["Tags"]) {
  h.assetImage.prop("name", undefined)
  // @ts-expect-error Assets do not load SF Symbols.
  h.assetImage.prop("systemName", "star")
  // @ts-expect-error Assets have no remote source.
  h.assetImage.prop("url", "https://example.invalid/a.png")
}
void sources

test("fit, crop, change, clear and restore a main-bundle name on one mounted image", async () => {
  const images: NativeNode[] = [], props = new Map<string, string>()
  let title = "", press: (() => void) | null = null
  const bridge: Bridge = {
    __suRoot: Object.create(null),
    __suCreate(kind) {
      const node: NativeNode = Object.create(null)
      if (kind === "assetImage") images.push(node)
      return node
    },
    __suSet(node, key, value) {
      if (node === images[0]) props.set(key, value)
      if (key === "title") title = value
    },
    __suInsert() {}, __suRemove() {}, __suListen(_, callback) { press = callback }
  }
  const scope = Scope.makeUnsafe()
  try {
    await Effect.runPromise(mount(bridge, AssetFixture, {}).pipe(Scope.provide(scope)))
    for (const [index, [button, name]] of [["Crop", "WideMarker"], ["Change source", "WideMarker"],
      ["Clear source", "VerticalMarker"], ["Restore", ""], ["Crop", "WideMarker"]].entries()) {
      if (index) press!()
      for (let i = 0; title !== button && i < 50; i++) await Bun.sleep(2)
      expect(title).toBe(button)
      expect(props.get("name")).toBe(name)
      expect(props.get("resizable")).toBe("{}")
      expect(JSON.parse(props.get("style")!)).toEqual(button === "Crop" ? { width: 120, height: 120, aspectRatio: "fit" }
        : { width: 120, height: 120, aspectRatio: "fill", clipped: {} })
    }
    expect(images).toHaveLength(1)
    const host = makeHost(bridge), asset = host.createElement("assetImage")
    expect(() => host.setProp(asset, "name", 4)).toThrow(TypeError)
    for (const key of ["systemName", "symbolRenderingMode", "url", "bundle", "path"]) {
      expect(() => host.setProp(asset, key, "x")).toThrow("unsupported property")
    }
    expect(() => host.setProp(host.createElement("symbolImage"), "name", "WideMarker")).toThrow("unsupported property")
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
