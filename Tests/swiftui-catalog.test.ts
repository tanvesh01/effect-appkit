import { expect, test } from "bun:test"
import { spawn, spawnSync } from "node:child_process"
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
import docc from "./swiftui-docc-pages.json"

const script = fileURLToPath(new URL("../scripts/swiftui-catalog.mjs", import.meta.url))

const root = "/documentation/swiftui"
const text = `${root}/text`
const init = `${text}/init(_:)-abcd1`
const otherInit = `${text}/init(_:)-abc23`
const video = "/documentation/avkit/videoplayer"
const page = (path: string, type: string) => ({ path, type, title: path })
const section = (title: string) => ({ title, type: "groupMarker" })
const apple = { interfaceLanguages: { swift: [{ ...page(root, "module"), children: [
  section("Views"), { ...page(text, "struct"), children: [section("Initializers"), page(init, "init"), page(otherInit, "init")] },
  section("Essentials"), page("/tutorials/start", "overview"), page(text, "struct"),
  { ...page(video, "struct"), external: true }, page(`${root}/unseen`, "protocol"), section("Empty"),
] }] } }
const symbol = (usr: string, path: string, kind: string) => ({ usr, path, kind, platforms: ["macos", "ios"], status: "generated", detail: "unrelated Kotlin binding" })
const coverage = [symbol("s:7SwiftUI4TextV", "Text", "swift.struct"), symbol("s:7SwiftUI4TextVA", "Text.init(_:)", "swift.init"),
  symbol("s:7SwiftUI4TextVB", "Text.init(_:)", "swift.init"), symbol("s:7SwiftUI11VideoPlayerV", "VideoPlayer", "swift.struct")]
const overlays = [symbol("s:14_AVKit_SwiftUI11VideoPlayerV", "VideoPlayer", "swift.struct")]
const partial = { status: "partial", binding: "Text", source: "src/swiftui.ts", test: "Tests/windows.swift" }
const bound = { status: "bound", binding: "textInit", source: "a.swift", test: "a.test.swift" }
// A reviewed decision not to bind: Apple's reason, Apple's page for the same path and the declaration's identifier.
const notExposed = (path: string, usr: string) => ({ status: "notExposed", usr, reason: "Apple: the method ignores this parameter.",
  source: `https://developer.apple.com${path}` })

function run(evidence: unknown, symbols = coverage) {
  const dir = mkdtempSync(join(tmpdir(), "swiftui-catalog-"))
  try {
    const files = [apple, symbols, overlays, evidence].map((data, i) => {
      const file = join(dir, `${i}.json`)
      writeFileSync(file, JSON.stringify(data))
      return file
    })
    return spawnSync("node", [script, ...files], { encoding: "utf8" })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

test("Apple paths survive deduplication, normalization, external modules and missing symbols", () => {
  const evidence = { [text]: partial, [init]: bound, [`${root}/unseen`]: notExposed(`${root}/unseen`, "s:7SwiftUI6UnseenP") }
  const result = run(evidence)
  expect(result.status).toBe(0)
  expect(run(evidence, [...coverage].reverse()).stdout).toBe(result.stdout)
  const { sections, rows } = JSON.parse(result.stdout)
  expect(sections).toEqual(["Empty", "Essentials", "Views"])
  const paths = rows.map((r: { path: string }) => r.path)
  expect(paths).toEqual([root, text, init, otherInit, video, "/tutorials/start", `${root}/unseen`].sort())
  const row = (path: string) => rows[paths.indexOf(path)]
  expect(row(text).sections).toEqual(["Essentials", "Views"])
  expect(row(text).match).toBe("candidate")
  expect(row(text).effect).toEqual(partial)
  for (const path of [init, otherInit]) {
    expect(row(path).match).toBe("ambiguous")
    expect(row(path).sections).toEqual(["Views"])
    expect(row(path).candidates.map((c: { usr: string }) => c.usr)).toEqual([coverage[1].usr, coverage[2].usr])
  }
  expect(row(init).effect).toEqual(bound)
  expect(row(otherInit).effect).toEqual({ status: "unassessed" })
  expect(row(video).flags).toEqual(["external"])
  expect(row(video).candidates).toEqual([{ usr: overlays[0].usr, path: "VideoPlayer", kind: "swift.struct", platforms: ["ios", "macos"] }])
  expect(row(`${root}/unseen`).match).toBe("unresolved")
  // Without a cached page the identifier is kept as cited; the decision has no binding or test.
  expect(row(`${root}/unseen`).effect).toEqual(notExposed(`${root}/unseen`, "s:7SwiftUI6UnseenP"))
  expect(row("/tutorials/start").candidates).toEqual([])
  expect(result.stdout).not.toContain("generated")
})

test("rejects stale or malformed evidence instead of dropping or promoting it", () => {
  for (const [input, message] of [
    [{ [`${text}/init(_:)`]: bound }, "Unknown Effect evidence path"],
    [{ [text]: { ...partial, status: "generated" } }, "Invalid Effect evidence"],
    [{ [text]: { ...partial, test: null } }, "Invalid Effect evidence"],
    [{ [text]: { ...bound, test: "" } }, "Invalid Effect evidence"],
    // A decision is not coverage: it cannot carry a binding or test, and needs its reason, Apple page and identifier.
    [{ [text]: { ...notExposed(text, "s:7SwiftUI4TextV"), binding: "Text" } }, "Invalid Effect evidence"],
    [{ [text]: { ...notExposed(text, "s:7SwiftUI4TextV"), test: "Tests/a.test.ts" } }, "Invalid Effect evidence"],
    [{ [text]: { ...notExposed(text, "s:7SwiftUI4TextV"), reason: " " } }, "Invalid Effect evidence"],
    [{ [text]: { ...notExposed(text, "s:7SwiftUI4TextV"), usr: undefined } }, "Invalid Effect evidence"],
    [{ [text]: notExposed(init, "s:7SwiftUI4TextV") }, "Invalid Effect evidence"],
    [{ [text]: { ...notExposed(text, "s:7SwiftUI4TextV"), source: "src/swiftui.ts" } }, "Invalid Effect evidence"],
    [[], "Effect evidence must be an object"],
  ] as const) {
    const result = run(input)
    expect(result.status).toBe(1)
    expect(result.stdout).toBe("")
    expect(result.stderr).toContain(message)
  }
})

// Real Apple DocC shapes (trimmed): an overload-group page and its members, a
// single-declaration page, a group whose members are not cached, and a group
// that does not cover every same-named SDK symbol.
const pages = docc.pages as Record<string, { identifier: { url: string }, metadata: { externalID: string } }>
const hint = `${root}/view/accessibilityhint(_:)`
const hintMembers = [`${hint}-3rdgs`, `${hint}-3i2vu`, `${hint}-6gek2`]
const frame = `${root}/view/frame(width:height:alignment:)`
const textInit = `${root}/text/init(_:)`
const subscript = `${root}/binding/subscript(_:)`
const hintUsr = (tail: string) => `s:7SwiftUI4ViewPAAE17accessibilityHintyAA15ModifiedContentVyxAA31AccessibilityAttachmentModifierVG${tail}`
const hintUsrs = [hintUsr("10Foundation23LocalizedStringResourceVF"), hintUsr("AA4TextVF"), hintUsr("AA18LocalizedStringKeyVF"), hintUsr("qd__SyRd__lF")]
const textUsrs = ["s:7SwiftUI4TextVyAC10Foundation12DateIntervalVcfc", "s:7SwiftUI4TextVyAC10Foundation16AttributedStringVcfc",
  "s:7SwiftUI4TextVyAC10Foundation23LocalizedStringResourceVcfc", "s:7SwiftUI4TextVyACSNy10Foundation4DateVGcfc",
  "s:7SwiftUI4TextVyACxcSyRzlufc", "s:7SwiftUI4TextVyAcA5ImageVcfc"]
const realityUsr = (c: string) => `s:7SwiftUI7BindingV012_RealityKit_aB00D10Foundation6EntityC10ObservableV10ComponentsVRszlEyACyqd__SgGqd__mcAE${c}Rd__luip`
const subscriptUsrs = ["s:7SwiftUI7BindingVAASMRzlEyACy7ElementQzG5IndexQzcip", realityUsr("9Component"), realityUsr("37_ImplicitlyAnimatableBuiltinComponent")]
const realCoverage = [
  ...hintUsrs.map(usr => symbol(usr, "View.accessibilityHint(_:)", "swift.method")),
  symbol("s:7SwiftUI4ViewPAAE5frame5width6height9alignmentQr14CoreFoundation7CGFloatVSg_AkA9AlignmentVtF", "View.frame(width:height:alignment:)", "swift.method"),
  ...textUsrs.map(usr => symbol(usr, "Text.init(_:)", "swift.init")),
  symbol(subscriptUsrs[0], "Binding.subscript(_:)", "swift.subscript"),
]
const realOverlays = subscriptUsrs.slice(1).map(usr => symbol(usr, "Binding.subscript(_:)", "swift.subscript"))
const realApple = { interfaceLanguages: { swift: [{ ...page(root, "module"), children: [section("Views"),
  ...[hint, ...hintMembers, frame].map(path => page(path, "method")), page(textInit, "init"), page(subscript, "subscript"),
  page(`${root}/view/accessibilityhint(_:isenabled:)`, "method")] }] } }

function writePages(dir: string, entries: Record<string, unknown>) {
  for (const [path, body] of Object.entries(entries)) {
    mkdirSync(dirname(join(dir, `${path}.json`)), { recursive: true })
    writeFileSync(join(dir, `${path}.json`), JSON.stringify(body))
  }
}

function resolveRows(cached: Record<string, unknown>) {
  const dir = mkdtempSync(join(tmpdir(), "swiftui-docc-"))
  try {
    writePages(join(dir, "docc"), cached)
    const files = [realApple, realCoverage, realOverlays, {}].map((data, i) => {
      writeFileSync(join(dir, `${i}.json`), JSON.stringify(data))
      return join(dir, `${i}.json`)
    })
    const result = spawnSync("node", [script, ...files, join(dir, "docc")], { encoding: "utf8" })
    return { result, rows: result.status === 0 ? JSON.parse(result.stdout).rows as any[] : [] }
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

test("DocC page identifiers resolve overloads offline and keep every name candidate", () => {
  // The fixture has Text's group page but none of its member pages.
  const { result, rows } = resolveRows(pages)
  expect(result.status).toBe(0)
  const row = (path: string) => rows.find(r => r.path === path)

  const group = row(hint)
  expect(group.match).toBe("overload-group")
  expect(group.candidates.map((c: { usr: string }) => c.usr)).toEqual([...hintUsrs].sort())
  expect(group.docc.declarations).toEqual([
    { path: null, usr: hintUsrs[0], basis: "overload-group-id", listed: true },
    ...hintMembers.map((path, i) => ({ path, usr: hintUsrs[i + 1], basis: "member-page", listed: true })),
  ])
  // A member page lists its siblings but identifies only itself.
  expect(row(hintMembers[0]).match).toBe("exact")
  expect(row(hintMembers[0]).docc).toEqual({ status: "exact", symbols: [{ usr: hintUsrs[1], language: "swift", listed: true }] })
  expect(row(hintMembers[0]).candidates).toHaveLength(4)
  expect(row(frame).match).toBe("exact")

  const text = row(textInit)
  expect(text.match).toBe("overload-group")
  expect(text.candidates).toHaveLength(6)
  expect(text.docc.declarations[0]).toEqual({ path: null, usr: textUsrs[1], basis: "overload-group-id", listed: true })
  expect(text.docc.declarations.slice(1)).toHaveLength(5)
  for (const member of text.docc.declarations.slice(1)) {
    expect(member).toMatchObject({ usr: null, basis: "unfetched", listed: false })
    expect(member.path).toStartWith(`${textInit}-`)
  }

  // The group documents two RealityKit overloads; the third same-named SDK
  // symbol stays a candidate and is not dropped or attached to the group.
  const sub = row(subscript)
  expect(sub.candidates.map((c: { usr: string }) => c.usr)).toEqual([...subscriptUsrs].sort())
  expect(sub.docc.declarations.map((d: { usr: string }) => d.usr)).toEqual([subscriptUsrs[1], subscriptUsrs[2]])

  const uncached = row(`${root}/view/accessibilityhint(_:isenabled:)`)
  expect(uncached.docc).toEqual({ status: "unfetched" })
  expect(uncached.match).toBe("unresolved")
})

test("DocC identities never promote an unlisted symbol, and a mislabeled page fails", () => {
  const foreign = structuredClone(pages[frame])
  foreign.metadata.externalID = "s:7SwiftUI4ViewPAAE5frameNotInSDK"
  const { result, rows } = resolveRows({ [frame]: foreign })
  expect(result.status).toBe(0)
  const row = rows.find(r => r.path === frame)
  expect(row.match).toBe("unlisted")
  expect(row.candidates).toHaveLength(1)
  expect(row.docc.symbols).toEqual([{ usr: "s:7SwiftUI4ViewPAAE5frameNotInSDK", language: "swift", listed: false }])

  const bad = resolveRows({ [frame]: pages[hint] }).result
  expect(bad.status).toBe(1)
  expect(bad.stderr).toContain(`DocC page does not describe ${frame}`)
})

function fetchDocc(args: string[]) {
  return new Promise<{ status: number | null, stdout: string, stderr: string }>(resolve => {
    const child = spawn("node", [script, "fetch-docc", ...args])
    let stdout = "", stderr = ""
    child.stdout.on("data", chunk => stdout += chunk)
    child.stderr.on("data", chunk => stderr += chunk)
    child.on("close", status => resolve({ status, stdout, stderr }))
  })
}

test("fetch-docc is bounded, caches pages, follows group members first and rejects bad pages", async () => {
  const requests: string[] = []
  const served: Record<string, unknown> = { ...pages, [`${root}/mislabeled`]: pages[frame] }
  const server = Bun.serve({ port: 0, fetch(request) {
    const path = decodeURIComponent(new URL(request.url).pathname).replace(/^\/tutorials\/data/, "").replace(/\.json$/, "")
    requests.push(path)
    return path in served ? Response.json(served[path]) : new Response("missing", { status: 404 })
  } })
  const dir = mkdtempSync(join(tmpdir(), "swiftui-fetch-"))
  const base = ["--base-url", `http://127.0.0.1:${server.port}`]
  try {
    const first = await fetchDocc([dir, "--limit", "2", "--members", ...base, hint, frame])
    expect(first.status).toBe(0)
    expect(JSON.parse(first.stdout)).toEqual({ requested: 2, cached: 0, fetched: [hint, hintMembers[0]], failed: [], deferred: 3 })

    const second = await fetchDocc([dir, "--limit", "5", "--members", ...base, hint, frame])
    expect(JSON.parse(second.stdout)).toEqual({ requested: 3, cached: 2, fetched: [hintMembers[1], hintMembers[2], frame], failed: [], deferred: 0 })
    expect(requests).toEqual([hint, hintMembers[0], hintMembers[1], hintMembers[2], frame])
    expect(JSON.parse(readFileSync(join(dir, `${hint}.json`), "utf8"))).toEqual(pages[hint])

    // Without --members only the named page is requested.
    requests.length = 0
    expect((await fetchDocc([dir, "--limit", "5", ...base, textInit])).status).toBe(0)
    expect(requests).toEqual([textInit])

    const failed = await fetchDocc([dir, "--limit", "5", ...base, `${root}/mislabeled`, `${root}/absent`])
    expect(failed.status).toBe(1)
    expect(JSON.parse(failed.stdout).failed).toEqual([
      { path: `${root}/mislabeled`, error: `DocC page does not describe ${root}/mislabeled` },
      { path: `${root}/absent`, error: "HTTP 404" },
    ])
    expect(existsSync(join(dir, `${root}/mislabeled.json`))).toBe(false)

    requests.length = 0
    for (const args of [[dir, frame], [dir, "--limit", "0", frame], [dir, "--limit", "1001", frame], [dir, "--limit", "1"],
      [dir, "--limit", "1", `${root}/../../etc`], [dir, "--limit", "1", "/documentation/SwiftUI/Text"]]) {
      const result = await fetchDocc([...args, ...base])
      expect(result.status).toBe(1)
      expect(result.stdout).toBe("")
    }
    expect(requests).toEqual([])
  } finally {
    server.stop(true)
    rmSync(dir, { recursive: true, force: true })
  }
})

test("fetch-docc selects catalog rows by match and still honors the limit", async () => {
  const requests: string[] = []
  const server = Bun.serve({ port: 0, fetch(request) {
    const path = decodeURIComponent(new URL(request.url).pathname).replace(/^\/tutorials\/data/, "").replace(/\.json$/, "")
    requests.push(path)
    return path in pages ? Response.json(pages[path]) : new Response("missing", { status: 404 })
  } })
  const dir = mkdtempSync(join(tmpdir(), "swiftui-fetch-"))
  try {
    const catalogFile = join(dir, "catalog.json")
    writeFileSync(catalogFile, JSON.stringify({ rows: [
      { path: hint, match: "ambiguous" }, { path: frame, match: "candidate" },
      { path: textInit, match: "ambiguous" }, { path: "/tutorials/start", match: "ambiguous" },
    ] }))
    const result = await fetchDocc([join(dir, "docc"), "--limit", "1", "--catalog", catalogFile, "--match", "ambiguous",
      "--base-url", `http://127.0.0.1:${server.port}`])
    expect(result.status).toBe(0)
    expect(JSON.parse(result.stdout)).toEqual({ requested: 1, cached: 0, fetched: [hint], failed: [], deferred: 1 })
    expect(requests).toEqual([hint])
  } finally {
    server.stop(true)
    rmSync(dir, { recursive: true, force: true })
  }
})

function auditFixture() {
  const dir = mkdtempSync(join(tmpdir(), "swiftui-audit-"))
  writePages(join(dir, "docc"), pages)
  const inputs = ["apple", "coverage", "overlays"].map(name => join(dir, `${name}.json`))
  for (const [i, data] of [realApple, realCoverage, realOverlays].entries()) writeFileSync(inputs[i], JSON.stringify(data))
  const run = (...args: string[]) => spawnSync("node", [script, "audit", ...inputs, join(dir, "docc"), ...args], { encoding: "utf8" })
  return { dir, run }
}

test("audit replays offline from pinned inputs and rejects stale inventories or DocC caches", () => {
  const { dir, run } = auditFixture()
  try {
    const first = run()
    expect(first.status).toBe(0)
    const result = JSON.parse(first.stdout)
    expect(result.totals).toEqual({ ambiguousPaths: 6, byStatus: { "overload-group": 3, exact: 3 }, overloadGroups: 3,
      groupsFullyResolved: 2, groupDeclarations: 12, rowsWithCandidatesOnOtherPages: 3, distinctCandidateUsrs: 13,
      candidateUsrsWithoutPage: 6, uncertainPaths: 2 })
    expect(result.uncertain.map((u: { path: string, reasons: string[] }) => [u.path, u.reasons])).toEqual([
      [subscript, ["same-named SDK candidate without a DocC page"]],
      [textInit, ["group member page not cached", "same-named SDK candidate without a DocC page"]],
    ])
    expect(result.mapping.find((m: { path: string }) => m.path === hintMembers[0]).candidatesOnOtherPages.map((c: { pages: string[] }) => c.pages))
      .toEqual([[hint], [hintMembers[1]], [hintMembers[2]]])
    expect(result.provenance.docc).toMatchObject({ pagesRead: 8 })
    const pin = join(dir, "pin.json")
    writeFileSync(pin, first.stdout)
    expect(run("--expect", pin).stdout).toBe(first.stdout)

    const stale = (label: string, change: () => void, undo: () => void, message: string) => {
      change()
      const result = run("--expect", pin)
      undo()
      expect([label, result.status, result.stdout]).toEqual([label, 1, ""])
      expect(result.stderr).toContain(message)
    }
    const coverageFile = join(dir, "coverage.json")
    stale("SDK inventory changed", () => writeFileSync(coverageFile, JSON.stringify([...realCoverage, symbol("s:7SwiftUI1XV", "X", "swift.struct")])),
      () => writeFileSync(coverageFile, JSON.stringify(realCoverage)), "coverage sha256")
    const member = join(dir, "docc", `${hintMembers[0]}.json`)
    stale("cached page rewritten", () => writeFileSync(member, JSON.stringify(pages[hintMembers[0]], null, 1)),
      () => writeFileSync(member, JSON.stringify(pages[hintMembers[0]])), "DocC cache reads sha256")
    stale("cached page deleted", () => rmSync(member), () => writeFileSync(member, JSON.stringify(pages[hintMembers[0]])), "(7 read, 8 missing; expected 8, 7)")
    const added = join(dir, "docc", `${textInit}-4k7ab.json`)
    stale("page added for an unfetched member", () => writeFileSync(added, JSON.stringify({ ...pages[hintMembers[0]],
      identifier: { interfaceLanguage: "swift", url: "doc://com.apple.SwiftUI/documentation/SwiftUI/Text/init(_:)-4k7ab" },
      metadata: { externalID: textUsrs[0] } })), () => rmSync(added), "DocC cache reads sha256")
    expect(run("--expect", pin).stdout).toBe(first.stdout)
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test("family export separates DocC declarations from uncertain candidates", () => {
  const { dir, run } = auditFixture()
  try {
    const pin = join(dir, "pin.json")
    writeFileSync(pin, run().stdout)
    const family = (prefix: string) => {
      const result = run("--family", prefix, "--expect", pin)
      expect(result.stderr).toBe("")
      return JSON.parse(result.stdout)
    }
    const hints = family(`${root}/view/accessibilityhint`)
    expect(hints.declarations.map((d: { page: string, usr: string, basis: string }) => [d.page, d.usr, d.basis])).toEqual([
      [hint, hintUsrs[0], "overload-group-id"],
      ...[1, 0, 2].map(i => [hintMembers[i], hintUsrs[i + 1], "member-page"]),
    ])
    const text = hints.declarations.find((d: { page: string }) => d.page === hintMembers[0])
    expect(text.applePaths).toEqual([hint, hintMembers[0]])
    expect(text.sdkPlatforms).toEqual(["ios", "macos"])
    expect(text.docPlatforms.find((p: { name: string }) => p.name === "macOS").introducedAt).toBe("11.0")
    expect(hints.declarations[0].docPlatforms.find((p: { name: string }) => p.name === "macOS").introducedAt).toBe("13.0")
    // accessibilityHint(_:isEnabled:) has no cached page and no SDK candidate here.
    expect(hints.uncertain).toEqual([{ path: `${root}/view/accessibilityhint(_:isenabled:)`, status: "unresolved",
      reasons: ["page not cached"], candidates: [], unresolvedMembers: [] }])

    const texts = family(textInit)
    expect(texts.declarations.map((d: { usr: string }) => d.usr)).toEqual([textUsrs[1]])
    expect(texts.uncertain[0].unresolvedMembers).toHaveLength(5)
    expect(texts.uncertain[0].unresolvedMembers.every((m: { usr: null }) => m.usr === null)).toBe(true)
    expect(texts.uncertain[0].candidates.map((c: { usr: string }) => c.usr)).toEqual(textUsrs.filter(usr => usr !== textUsrs[1]))

    const subscripts = family(subscript)
    expect(subscripts.declarations.map((d: { usr: string }) => d.usr)).toEqual([subscriptUsrs[1], subscriptUsrs[2]])
    expect(subscripts.uncertain[0].candidates).toEqual([{ usr: subscriptUsrs[0], kind: "swift.subscript", sdkPlatforms: ["ios", "macos"] }])

    // A page whose identifier the SDK inventory lacks never becomes a declaration.
    const foreign = structuredClone(pages[frame])
    foreign.metadata.externalID = "s:7SwiftUI4ViewPAAE5frameNotInSDK"
    writeFileSync(join(dir, "docc", `${frame}.json`), JSON.stringify(foreign))
    const unlisted = run("--family", frame)
    expect(unlisted.status).toBe(0)
    expect(JSON.parse(unlisted.stdout)).toMatchObject({ declarations: [], uncertain: [{ path: frame, status: "unlisted",
      reasons: ["page identifier not in SDK inventory", "same-named SDK candidate without a DocC page"] }] })
    expect(run("--family", frame, "--expect", pin).stderr).toContain("DocC cache reads sha256")

    for (const prefix of [root, `${root}/nothing`]) {
      const result = run("--family", prefix)
      expect([prefix, result.status, result.stdout]).toEqual([prefix, 1, ""])
    }
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test("work queue keeps group evidence off individual overloads and splits platform lanes", () => {
  const dir = mkdtempSync(join(tmpdir(), "swiftui-queue-"))
  try {
    const late = structuredClone(pages[hintMembers[2]]) as any
    late.metadata.platforms = late.metadata.platforms.map((p: { name: string }) => p.name === "iOS" ? { ...p, introducedAt: "18.0" } : p)
    writePages(join(dir, "docc"), { ...pages, [hintMembers[2]]: late })
    const apple = structuredClone(realApple)
    apple.interfaceLanguages.swift[0].children.push(page(`${root}/building-layouts`, "article") as any,
      { ...page("/documentation/avkit/videoplayer", "struct"), external: true } as any)
    // The group page is partial; only the Text overload has its own evidence.
    const cite = (status: string) => ({ status, binding: "style.accessibilityHint", source: "src/style.ts", test: "Tests/a.test.ts" })
    const evidence = { [hint]: cite("partial"), [hintMembers[0]]: cite("bound") }
    const inputs = ["apple", "coverage", "overlays", "evidence"].map(name => join(dir, `${name}.json`))
    for (const [i, data] of [apple, realCoverage, realOverlays, evidence].entries()) writeFileSync(inputs[i], JSON.stringify(data))
    const run = (...args: string[]) => spawnSync("node", [script, "queue", ...inputs, join(dir, "docc"), ...args], { encoding: "utf8" })
    const first = run("--batches", "2")
    expect(first.stderr).toBe("")
    const queue = JSON.parse(first.stdout)
    expect(queue.pages).toEqual({ module: [root], guide: [`${root}/building-layouts`], external: ["/documentation/avkit/videoplayer"], other: [] })
    const family = (name: string) => queue.families.find((f: { family: string }) => f.family === name)
    expect(family(`${root}/view/accessibilityhint`)).toEqual({ family: `${root}/view/accessibilityhint`, rows: 5,
      evidence: { bound: 1, partial: 1, notExposed: 0, unassessed: 3 }, partialPaths: [hint], needsPage: 1,
      lanes: { both: { needsReview: 2, followUp: 0, bound: 1, notExposed: 0 }, macOS: { needsReview: 1, followUp: 0, bound: 0, notExposed: 0 },
        iOS: { needsReview: 0, followUp: 0, bound: 0, notExposed: 0 } },
      blocked: 0, uncertain: 1 })
    expect(queue.families.map((f: { family: string }) => f.family)).not.toContain(root)

    const [hints] = queue.lanes.both
    expect(hints.family).toBe(`${root}/view/accessibilityhint`)
    // The canonical overload on the partial group page keeps the path evidence but still needs review.
    const canonical = hints.needsReview.find((d: { usr: string }) => d.usr === hintUsrs[0])
    expect(canonical).toMatchObject({ page: hint, basis: "overload-group-id", ownEvidence: "unassessed", pathEvidence: [{ path: hint, status: "partial" }] })
    expect(hints.needsReview.map((d: { usr: string }) => d.usr)).toEqual([hintUsrs[0], hintUsrs[2]])
    expect(hints.bound).toEqual([{ usr: hintUsrs[1], page: hintMembers[0] }])
    expect(hints.partialPaths).toEqual([hint])
    expect(hints.needsPage).toEqual([`${root}/view/accessibilityhint(_:isenabled:)`])
    // An iOS 18 overload is not dropped: it waits in the macOS lane with its iOS reason.
    expect(queue.lanes.macOS[0].needsReview).toEqual([expect.objectContaining({ usr: hintUsrs[3], page: hintMembers[2],
      notReadyOn: { iOS: ["introduced in iOS 18.0, after target 17.0"] } })])
    expect(queue.lanes.iOS).toEqual([])
    // Apple introduced the RealityKit subscripts in OS 26, after both targets; the third stays uncertain.
    expect(family(`${root}/binding`)).toMatchObject({ blocked: 2, uncertain: 1 })

    // A partial row on an overload's own page stays open for follow-up.
    writeFileSync(inputs[3], JSON.stringify({ ...evidence, [hintMembers[1]]: cite("partial") }))
    const followUp = JSON.parse(run("--batches", "2").stdout).lanes.both[0]
    expect(followUp.followUp.map((d: { usr: string, ownEvidence: string }) => [d.usr, d.ownEvidence])).toEqual([[hintUsrs[2], "partial"]])
    expect(followUp.partialPaths).toEqual([hint, hintMembers[1]])

    // A reviewed notExposed overload stays listed with its reason, but is neither bound nor work.
    const decided = { ...evidence, [hintMembers[1]]: notExposed(hintMembers[1], hintUsrs[2]) }
    writeFileSync(inputs[3], JSON.stringify(decided))
    const after = JSON.parse(run("--batches", "100").stdout)
    const hintFamily = after.families.find((f: { family: string }) => f.family === `${root}/view/accessibilityhint`)
    expect([hintFamily.evidence, hintFamily.lanes.both]).toEqual([{ bound: 1, partial: 1, notExposed: 1, unassessed: 2 },
      { needsReview: 1, followUp: 0, bound: 1, notExposed: 1 }])
    expect([after.totals.evidence.notExposed, after.totals.evidence.bound, after.totals.declarations.both.notExposed]).toEqual([1, 1, 1])
    // The family keeps its open canonical overload, so it stays a batch, ranked by that count alone.
    expect(after.lanes.both.find((b: { family: string }) => b.family === `${root}/view/accessibilityhint`)).toMatchObject({ needsReview: [expect.objectContaining({ usr: hintUsrs[0] })],
      bound: [{ usr: hintUsrs[1], page: hintMembers[0] }], notExposed: [{ usr: hintUsrs[2], page: hintMembers[1] }] })
    // A decision names one declaration, so it cannot sit on an overload-group page.
    writeFileSync(inputs[3], JSON.stringify({ ...decided, [hint]: notExposed(hint, hintUsrs[0]) }))
    expect(run("--batches", "2").stderr).toContain(`Effect evidence ${hint}: the DocC page does not document`)
    // The cached page must document the cited declaration.
    writeFileSync(inputs[3], JSON.stringify({ ...evidence, [hintMembers[1]]: notExposed(hintMembers[1], hintUsrs[1]) }))
    expect(run("--batches", "2").stderr).toContain(`Effect evidence ${hintMembers[1]}: the DocC page does not document ${hintUsrs[1]}`)
    writeFileSync(inputs[3], JSON.stringify(evidence))

    const pin = join(dir, "pin.json")
    writeFileSync(pin, first.stdout)
    expect(run("--batches", "2", "--expect", pin).stdout).toBe(first.stdout)
    writeFileSync(inputs[3], JSON.stringify({ ...evidence, [frame]: cite("partial") }))
    const stale = run("--batches", "2", "--expect", pin)
    expect([stale.status, stale.stdout]).toEqual([1, ""])
    expect(stale.stderr).toContain("evidence sha256")
    for (const n of ["0", "101", "x"]) expect(run("--batches", n).status).toBe(1)
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test("button inventory keeps unresolved View members, SDK-only declarations and path-level citations separate", () => {
  const dir = mkdtempSync(join(tmpdir(), "swiftui-button-"))
  try {
    const names = ["button", "buttonrole/cancel", "plainbuttonstyle", "primitivebuttonstyleconfiguration/label",
      "controlsize/mini", "buttonbordershape", "menubuttonstyle", "buttontogglestyle", "view/body"]
    const children = [...names.map(name => page(`${root}/${name}`, "struct")), page(hint, "method"), page(hintMembers[0], "method")]
    const extra = symbol("s:7SwiftUI6ButtonV4bodyQrvp", "Button.body", "swift.property")
    const files = [{ interfaceLanguages: { swift: [{ ...page(root, "module"), children }] } }, realCoverage,
      [extra], { [hint]: partial }].map((data, i) => {
      const file = join(dir, `${i}.json`)
      writeFileSync(file, JSON.stringify(data))
      return file
    })
    writePages(join(dir, "docc"), { [hint]: pages[hint], [hintMembers[0]]: pages[hintMembers[0]] })
    const run = (...args: string[]) => spawnSync("node", [script, "button", ...files, join(dir, "docc"), ...args], { encoding: "utf8" })
    const first = run()
    expect(first.stderr).toBe("")
    const { counts, groups, provenance } = JSON.parse(first.stdout)
    expect(groups.button.sdkWithoutCandidatePage).toEqual([{ kind: extra.kind, path: extra.path, usr: extra.usr, platforms: ["ios", "macos"] }])
    expect([counts.button.pages, counts.role.pages, counts.styles.pages, counts.controlOptions.pages]).toEqual([1, 1, 2, 2])
    expect(counts.inheritedView).toEqual({ pages: 3, uncertainPages: 3, resolvedDeclarations: 2, citedPages: 1, sdkWithoutCandidatePage: 1 })
    expect(groups.inheritedView.pages).toContainEqual(expect.objectContaining({ path: hintMembers[0], pathEvidence: { status: "unassessed" } }))
    expect(groups.inheritedView.pages).toContainEqual(expect.objectContaining({ path: `${root}/view/body`, match: "unresolved" }))
    const pin = join(dir, "pin.json")
    writeFileSync(pin, first.stdout)
    expect(run("--expect", pin).stdout).toBe(first.stdout)
    writeFileSync(pin, JSON.stringify({ provenance, inventorySha256: "stale" }))
    expect(run("--expect", pin).stderr).toContain("Button inventory changed")
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})
