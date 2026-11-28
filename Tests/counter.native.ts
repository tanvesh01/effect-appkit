import { nativeFixture } from "effect-appkit/testing"

const count = (n: number) => ({ role: "AXButton", label: `Count: ${n}` })
console.log(nativeFixture([
  { action: "expectFocused", target: count(0) },
  { action: "press", target: count(0) },
  { action: "expect", target: count(1) }
]))
