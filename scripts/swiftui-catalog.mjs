import { createHash } from "node:crypto"
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { parseArgs } from "node:util"

const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0
// DocC gives a page that documents several overloads the canonical overload's
// precise identifier plus this suffix (swift-docc-symbolkit, overload groups).
const overloadGroup = "::OverloadGroup"
const maxFetch = 1000

// A cached DocC page lives at <dir><path>.json, e.g. docc/documentation/swiftui/view/frame().json.
function pageFile(dir, path) {
  if (!/^\/documentation(\/[^/]+)+$/.test(path) || path !== path.toLowerCase() ||
      path.split("/").some(segment => segment === "." || segment === "..")) {
    throw new Error(`Not an Apple documentation path: ${path}`)
  }
  return join(dir, `${path}.json`)
}

// doc://com.apple.SwiftUI/documentation/SwiftUI/Text/init(_:)-4k7ab -> /documentation/swiftui/text/init(_:)-4k7ab
function docPath(identifier) {
  const path = /^doc:\/\/[^/]+(\/documentation\/.+)$/.exec(identifier)?.[1]
  if (!path) throw new Error(`Not a DocC documentation identifier: ${identifier}`)
  return path.toLowerCase()
}

function checkPage(page, path) {
  const url = page?.identifier?.url
  if (typeof url !== "string" || docPath(url) !== path) throw new Error(`DocC page does not describe ${path}`)
}

// Every cache lookup and the hash of what it found, so an audit can pin the
// exact DocC evidence it used, including pages that were absent.
const pageReads = new Map()
const sha256 = data => createHash("sha256").update(data).digest("hex")

function readPage(dir, path) {
  const file = pageFile(dir, path)
  if (!existsSync(file)) {
    pageReads.set(path, "missing")
    return null
  }
  const body = readFileSync(file)
  pageReads.set(path, sha256(body))
  const page = JSON.parse(body.toString("utf8"))
  checkPage(page, path)
  return page
}

// The precise identifiers a page gives itself, including language variants that
// replace metadata.externalID. Variant patches to references are not identities.
function pageSymbols(page) {
  const symbols = []
  if (typeof page.metadata?.externalID === "string") {
    symbols.push({ usr: page.metadata.externalID, language: page.identifier.interfaceLanguage ?? null })
  }
  for (const { traits, patch } of page.variantOverrides ?? []) {
    for (const op of patch ?? []) {
      if (op.path === "/metadata/externalID" && op.op !== "remove" && typeof op.value === "string") {
        symbols.push({ usr: op.value, language: (traits ?? []).map(trait => trait.interfaceLanguage).join(",") || null })
      }
    }
  }
  return symbols
}

// Only an overload-group page documents its otherDeclarations. A member page
// lists the same siblings, but documents only itself.
function memberPaths(page) {
  const paths = new Set()
  for (const section of page.primaryContentSections ?? []) {
    if (section.kind !== "declarations") continue
    for (const declaration of section.declarations ?? []) {
      for (const other of declaration.otherDeclarations?.declarations ?? []) paths.add(docPath(other.identifier))
    }
  }
  return [...paths]
}

// Identity comes only from page JSON. Missing pages stay unfetched, and group
// members without a cached page keep a null identifier.
function resolve(dir, path, candidates) {
  const page = dir && path.startsWith("/documentation/") ? readPage(dir, path) : null
  if (!page) return { status: "unfetched" }
  const listed = new Set(candidates.map(candidate => candidate.usr))
  const symbols = pageSymbols(page).map(symbol => ({ ...symbol, listed: listed.has(symbol.usr) }))
  if (!symbols.length) return { status: "no-symbol" }
  const group = symbols.find(symbol => symbol.usr.endsWith(overloadGroup))
  if (!group) return { status: symbols.some(symbol => symbol.listed) ? "exact" : "unlisted", symbols }
  const primary = group.usr.slice(0, -overloadGroup.length)
  const declarations = [{ path: null, usr: primary, basis: "overload-group-id", listed: listed.has(primary) }]
  for (const memberPath of memberPaths(page)) {
    const member = readPage(dir, memberPath)
    const usr = typeof member?.metadata?.externalID === "string" && !member.metadata.externalID.endsWith(overloadGroup)
      ? member.metadata.externalID : null
    declarations.push({ path: memberPath, usr, basis: usr ? "member-page" : "unfetched", listed: listed.has(usr) })
  }
  return { status: "overload-group", symbols, declarations }
}

async function fetchPages(dir, paths, { limit, members, baseURL }) {
  const queue = [...new Set(paths)]
  const seen = new Set(queue)
  const report = { requested: 0, cached: 0, fetched: [], failed: [], deferred: 0 }
  while (queue.length) {
    const path = queue.shift()
    const file = pageFile(dir, path)
    let page = readPage(dir, path)
    if (page) report.cached++
    else if (report.requested >= limit) {
      report.deferred++
      continue
    } else {
      report.requested++
      try {
        const response = await fetch(new URL(`/tutorials/data${encodeURI(path)}.json`, baseURL))
        if (!response.ok) throw new Error(`HTTP ${response.status}`)
        const body = await response.text()
        page = JSON.parse(body)
        checkPage(page, path)
        mkdirSync(dirname(file), { recursive: true })
        writeFileSync(`${file}.tmp`, body)
        renameSync(`${file}.tmp`, file)
        report.fetched.push(path)
      } catch (error) {
        report.failed.push({ path, error: error.message })
        continue
      }
    }
    // Fetch a group's members next, so the limit leaves whole groups resolved.
    if (members && pageSymbols(page).some(symbol => symbol.usr.endsWith(overloadGroup))) {
      queue.unshift(...memberPaths(page).filter(member => !seen.has(member) && seen.add(member)))
    }
  }
  return report
}

// Swift USRs start with a length-prefixed module. A cross-import overlay like
// _AVKit_SwiftUI belongs under Apple's AVKit pages, not under SwiftUI. Leave
// unrecognized manglings (e.g. imported ObjC types) unresolved rather than guess.
function moduleName(usr) {
  const prefix = /^s:(\d+)(.*)$/.exec(usr)
  if (!prefix) return null
  const module = prefix[2].slice(0, Number(prefix[1]))
  return (/^_([^_]+)_(?:SwiftUI|Swift)?$/.exec(module)?.[1] ?? module).toLowerCase()
}

function indexSymbols(coverage, overlays) {
  const index = new Map()
  for (const { usr, path, kind, platforms } of [...coverage, ...overlays]) {
    const module = moduleName(usr)
    if (!module) continue
    const docKind = kind.split(".").at(-1)
    const slug = path.toLowerCase().replaceAll(".", "/").replace(/[<>]/g, "_")
    const key = `${module}/${slug}#${docKind}`
    if (!index.has(key)) index.set(key, new Map())
    const group = index.get(key)
    if (!group.has(usr)) group.set(usr, { usr, path, kind, platforms: new Set() })
    for (const platform of platforms) group.get(usr).platforms.add(platform)
  }
  return index
}

function catalog(apple, coverage, overlays, evidence, doccDir) {
  const symbols = indexSymbols(coverage, overlays)
  const pages = new Map()
  const sections = new Set()

  function visit(node, section, isRoot = false) {
    if (node.path) {
      if (!pages.has(node.path)) pages.set(node.path, {
        path: node.path, title: node.title, type: node.type, sections: new Set(), flags: new Set(),
      })
      const page = pages.get(node.path)
      if (section !== null) page.sections.add(section)
      for (const flag of ["beta", "deprecated", "external"]) if (node[flag]) page.flags.add(flag)
    }
    // Only root-level group markers define sections. Nested markers are topic
    // headings; their siblings and descendants keep the outer section.
    for (const child of node.children ?? []) {
      if (isRoot && child.type === "groupMarker") {
        section = child.title
        sections.add(section)
      }
      visit(child, section)
    }
  }
  // Prefer the Swift title and kind when a path occurs in multiple languages.
  const { swift, ...others } = apple.interfaceLanguages
  for (const roots of [swift, ...Object.keys(others).sort().map(key => others[key])]) {
    for (const root of roots) visit(root, null, true)
  }

  if (!evidence || typeof evidence !== "object" || Array.isArray(evidence)) {
    throw new Error("Effect evidence must be an object keyed by Apple documentation path")
  }
  const text = field => typeof field === "string" && field.trim() !== ""
  for (const [path, item] of Object.entries(evidence)) {
    if (!pages.has(path)) throw new Error(`Unknown Effect evidence path: ${path}`)
    // notExposed is a reviewed decision with Apple's reason, its page and the declaration's precise identifier. It has
    // no binding or test, so it cannot be read as coverage.
    const valid = item?.status === "notExposed"
      ? text(item.reason) && text(item.usr) && item.source === `https://developer.apple.com${path}` &&
        !["binding", "test"].some(key => Object.hasOwn(item, key))
      : ["partial", "bound"].includes(item?.status) && [item.binding, item.source, item.test].every(text)
    if (!valid) throw new Error(`Invalid Effect evidence: ${path}`)
  }

  const rows = [...pages.values()].sort((a, b) => compare(a.path, b.path)).map(page => {
    const { path, type } = page
    // DocC kind/hash disambiguators can occur on any symbol component. Stripping
    // them only finds candidates; even a unique hit is not proof of identity.
    const doc = /^\/documentation\/([^/]+)\/(.+)$/.exec(path.toLowerCase())
    const slug = doc?.[2].replace(/-(?:swift\.[a-z.]+|[a-z0-9]{4,6})(?=\/|$)/g, "")
    const candidates = [...(symbols.get(`${doc?.[1]}/${slug}#${type}`)?.values() ?? [])]
      .sort((a, b) => compare(a.usr, b.usr))
      .map(symbol => ({ ...symbol, platforms: [...symbol.platforms].sort() }))
    const item = evidence[path]
    const docc = resolve(doccDir, path, candidates)
    // A decision names one declaration. A cached page must document that one only, in every language variant.
    if (item?.status === "notExposed" && docc.status !== "unfetched" &&
        !(docc.status !== "overload-group" && docc.symbols?.length && docc.symbols.every(symbol => symbol.usr === item.usr))) {
      throw new Error(`Effect evidence ${path}: the DocC page does not document ${item.usr} alone`)
    }
    return {
      ...page, sections: [...page.sections].sort(), flags: [...page.flags].sort(),
      // A DocC result replaces the name match but keeps every name candidate.
      match: ["exact", "unlisted", "overload-group"].includes(docc.status) ? docc.status
        : candidates.length > 1 ? "ambiguous" : candidates.length ? "candidate" : "unresolved",
      candidates,
      docc,
      // These are citations supplied by the caller, not native test results.
      effect: item?.status === "notExposed" ? { status: item.status, usr: item.usr, reason: item.reason, source: item.source }
        : item ? { status: item.status, binding: item.binding, source: item.source, test: item.test }
        : { status: "unassessed" },
    }
  })
  return { sections: [...sections].sort(), rows }
}

// The pinned inputs and DocC cache reads that produced an audit. Comparing it
// with --expect rejects a changed inventory or cache instead of trusting it.
function provenance(inputs) {
  const reads = [...pageReads].sort(([a], [b]) => compare(a, b))
  return {
    tool: { path: "scripts/swiftui-catalog.mjs", sha256: sha256(readFileSync(new URL(import.meta.url))) },
    inputs: Object.fromEntries(Object.entries(inputs).map(([name, file]) => [name, { sha256: sha256(readFileSync(file)) }])),
    docc: {
      pagesRead: reads.filter(([, hash]) => hash !== "missing").length,
      pagesMissing: reads.filter(([, hash]) => hash === "missing").length,
      sha256: sha256(reads.map(([path, hash]) => `${path}\t${hash}\n`).join("")),
    },
  }
}

function checkProvenance(actual, file) {
  const expected = JSON.parse(readFileSync(file, "utf8")).provenance
  if (!expected?.inputs || !expected.docc) throw new Error(`No provenance in ${file}`)
  const stale = []
  for (const name of new Set([...Object.keys(expected.inputs), ...Object.keys(actual.inputs)])) {
    if (expected.inputs[name]?.sha256 !== actual.inputs[name]?.sha256) stale.push(`${name} sha256 ${actual.inputs[name]?.sha256} != ${expected.inputs[name]?.sha256}`)
  }
  if (expected.docc.sha256 !== actual.docc.sha256) {
    stale.push(`DocC cache reads sha256 ${actual.docc.sha256} != ${expected.docc.sha256} (${actual.docc.pagesRead} read, ${actual.docc.pagesMissing} missing; expected ${expected.docc.pagesRead}, ${expected.docc.pagesMissing})`)
  }
  if (stale.length) throw new Error(`Stale provenance against ${file}:\n  ${stale.join("\n  ")}`)
}

// Which DocC page identifies each SDK symbol. Group IDs point at the group page.
function pageOwners(rows) {
  const owners = new Map()
  const own = (usr, page) => (owners.get(usr) ?? owners.set(usr, new Set()).get(usr)).add(page)
  for (const row of rows) {
    for (const symbol of row.docc.symbols ?? []) if (!symbol.usr.endsWith(overloadGroup)) own(symbol.usr, row.path)
    for (const declaration of row.docc.declarations ?? []) if (declaration.usr) own(declaration.usr, declaration.path ?? row.path)
  }
  return owners
}

// One row's DocC identities, the same-named SDK symbols other pages identify,
// those no page identifies, and every reason the row is not settled.
function settle(row, owners) {
  const claimed = new Set([
    ...(row.docc.symbols ?? []).map(symbol => symbol.usr).filter(usr => !usr.endsWith(overloadGroup)),
    ...(row.docc.declarations ?? []).map(declaration => declaration.usr).filter(Boolean),
  ])
  const others = row.candidates.filter(candidate => !claimed.has(candidate.usr))
  const onOtherPages = others.filter(c => owners.has(c.usr)).map(c => ({ usr: c.usr, pages: [...owners.get(c.usr)].sort() }))
  const withoutPage = others.filter(c => !owners.has(c.usr))
  const reasons = []
  const { status } = row.docc
  if (status === "unfetched") reasons.push("page not cached")
  if (status === "no-symbol") reasons.push("page has no precise identifier")
  if (status === "unlisted") reasons.push("page identifier not in SDK inventory")
  if (row.docc.declarations?.some(d => !d.usr)) reasons.push("group member page not cached")
  if (row.docc.declarations?.some(d => d.usr && !d.listed)) reasons.push("group member not in SDK inventory")
  if (status !== "unfetched" && withoutPage.length) reasons.push("same-named SDK candidate without a DocC page")
  return { onOtherPages, withoutPage, reasons }
}

// The compact audit of every path whose name matches several SDK symbols.
function audit(result) {
  const owners = pageOwners(result.rows)
  const rows = result.rows.filter(row => row.candidates.length > 1)
  const totals = { ambiguousPaths: rows.length, byStatus: {}, overloadGroups: 0, groupsFullyResolved: 0, groupDeclarations: 0,
    rowsWithCandidatesOnOtherPages: 0, distinctCandidateUsrs: 0, candidateUsrsWithoutPage: 0, uncertainPaths: 0 }
  const uncertain = []
  const mapping = rows.map(row => {
    totals.byStatus[row.match] = (totals.byStatus[row.match] ?? 0) + 1
    const { onOtherPages, withoutPage, reasons } = settle(row, owners)
    const entry = { path: row.path, kind: row.type, status: row.match, candidates: row.candidates.length }
    if (row.docc.declarations) {
      totals.overloadGroups++
      totals.groupDeclarations += row.docc.declarations.length
      if (row.docc.declarations.every(d => d.usr && d.listed)) totals.groupsFullyResolved++
      entry.groupId = row.docc.symbols.find(symbol => symbol.usr.endsWith(overloadGroup)).usr
      entry.declarations = row.docc.declarations.map(({ path, usr, listed }) => ({ path, usr, listed }))
    } else if (row.docc.symbols) {
      entry.symbols = row.docc.symbols
    }
    if (onOtherPages.length) {
      entry.candidatesOnOtherPages = onOtherPages
      totals.rowsWithCandidatesOnOtherPages++
    }
    if (withoutPage.length) entry.candidatesWithoutPage = withoutPage.map(c => c.usr)
    if (reasons.length) {
      entry.uncertain = reasons
      uncertain.push({ path: row.path, status: row.match, reasons, candidatesWithoutPage: entry.candidatesWithoutPage ?? [] })
    }
    return entry
  })
  const usrs = new Set(rows.flatMap(row => row.candidates.map(c => c.usr)))
  totals.distinctCandidateUsrs = usrs.size
  totals.candidateUsrsWithoutPage = [...usrs].filter(usr => !owners.has(usr)).length
  totals.uncertainPaths = uncertain.length
  return { schema: "effect-swiftui/docc-overload-audit@2", totals, uncertain, mapping }
}

// Declarations for one API family (an Apple path prefix) for a binding worker.
// Only listed DocC identities become declarations; everything else is uncertain.
// The DocC declarations of a set of rows, and every row that is not settled.
// Only listed DocC identities become declarations; everything else is uncertain.
function familyDeclarations(result, doccDir, rows, inFamily) {
  const owners = pageOwners(result.rows)
  const sdk = new Map()
  for (const row of result.rows) for (const c of row.candidates) sdk.set(c.usr, c)
  const declarations = new Map()
  const declare = (usr, page, basis, applePath) => {
    if (!declarations.has(usr)) {
      const { kind, platforms } = sdk.get(usr)
      const doc = readPage(doccDir, page)
      declarations.set(usr, { usr, kind, page, basis, sdkPlatforms: platforms,
        docPlatforms: doc?.metadata?.platforms ?? null, docDeprecated: Boolean(doc?.deprecationSummary), applePaths: new Set() })
    }
    declarations.get(usr).applePaths.add(applePath)
  }
  const uncertain = []
  const elsewhere = []
  for (const row of rows) {
    for (const symbol of row.docc.symbols ?? []) {
      if (symbol.listed && !symbol.usr.endsWith(overloadGroup)) declare(symbol.usr, row.path, "page", row.path)
    }
    for (const d of row.docc.declarations ?? []) {
      if (d.usr && d.listed) declare(d.usr, d.path ?? row.path, d.path ? "member-page" : "overload-group-id", row.path)
    }
    const { onOtherPages, withoutPage, reasons } = settle(row, owners)
    const outside = onOtherPages.filter(c => !c.pages.some(inFamily))
    if (outside.length) elsewhere.push({ path: row.path, candidates: outside })
    if (reasons.length) {
      uncertain.push({ path: row.path, status: row.match, reasons,
        candidates: (row.docc.status === "unfetched" ? row.candidates : withoutPage).map(({ usr, kind, platforms }) => ({ usr, kind, sdkPlatforms: platforms })),
        unresolvedMembers: (row.docc.declarations ?? []).filter(d => !d.usr || !d.listed).map(({ path, usr }) => ({ path, usr })) })
    }
  }
  return {
    declarations: [...declarations.values()].sort((a, b) => compare(a.page, b.page) || compare(a.usr, b.usr))
      .map(d => ({ ...d, applePaths: [...d.applePaths].sort() })),
    uncertain, candidatesOnPagesOutsideFamily: elsewhere,
  }
}

// Declarations for one API family (an Apple path prefix) for a binding worker.
function familyExport(result, doccDir, prefix) {
  const rows = result.rows.filter(row => row.path.startsWith(prefix))
  if (!rows.length) throw new Error(`No Apple documentation paths start with ${prefix}`)
  return { schema: "effect-swiftui/docc-family@1", family: prefix,
    ...familyDeclarations(result, doccDir, rows, page => page.startsWith(prefix)) }
}

// Package.swift platforms. A declaration Apple introduced later, or does not
// document on a target, is blocked rather than assumed available.
const targets = { macOS: "14.0", iOS: "17.0" }
const guideTypes = new Set(["article", "overview", "sampleCode", "collection"])
const versionAfter = (a, b) => {
  const [x, y] = [a, b].map(v => String(v).split(".").map(Number))
  for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] ?? 0) !== (y[i] ?? 0)) return (x[i] ?? 0) > (y[i] ?? 0)
  return false
}

// SwiftUI's View protocol holds most modifiers, so each View member name is
// its own family; every other family is one top-level page and its members.
function familyOf(path) {
  const doc = /^\/documentation\/([^/]+)(?:\/([^/]+))?(?:\/([^/]+))?/.exec(path)
  if (!doc) return null
  const [, module, top, member] = doc
  if (!top) return `/documentation/${module}`
  if (module === "swiftui" && top === "view" && member) return `/documentation/swiftui/view/${member.replace(/[(-].*$/, "")}`
  return `/documentation/${module}/${top}`
}

function category(row) {
  if (!row.path.startsWith("/documentation/") || guideTypes.has(row.type)) return "guide"
  if (row.type === "module") return "module"
  return row.flags.includes("external") ? "external" : "symbol"
}

// Per-target reasons a declaration cannot start a binding batch now. A
// declaration ready on one target only goes to that target's lane.
function availability(declaration) {
  const shared = declaration.docDeprecated ? ["deprecated"] : []
  const byTarget = {}
  for (const [name, target] of Object.entries(targets)) {
    const reasons = []
    const sdk = name.toLowerCase()
    if (!declaration.sdkPlatforms.includes(sdk)) reasons.push(`not in SDK inventory for ${sdk}`)
    const entry = declaration.docPlatforms?.find(platform => platform.name === name)
    if (!entry) reasons.push(`no DocC availability on ${name}`)
    else {
      if (entry.unavailable) reasons.push(`unavailable on ${name}`)
      if (versionAfter(entry.introducedAt, target)) reasons.push(`introduced in ${name} ${entry.introducedAt}, after target ${target}`)
      if (entry.deprecated || entry.deprecatedAt) reasons.push(`deprecated on ${name}`)
      if (entry.beta) reasons.push(`beta on ${name}`)
    }
    byTarget[name] = reasons
  }
  const ready = shared.length ? [] : Object.keys(targets).filter(name => !byTarget[name].length)
  const lane = ready.length === Object.keys(targets).length ? "both" : ready.length === 1 ? ready[0] : null
  return { lane, shared, byTarget }
}

const lanes = ["both", ...Object.keys(targets)]

// Families with their coverage gaps, and the next batches of declarations whose
// identity and availability come from DocC. Evidence is copied, never inferred:
// it settles a declaration only on a page that identifies that one declaration.
function workQueue(result, doccDir, batchCount) {
  const families = new Map()
  const pages = { module: [], guide: [], external: [], other: [] }
  for (const row of result.rows) {
    const kind = category(row)
    const family = kind === "symbol" ? familyOf(row.path) : null
    if (!family) {
      pages[kind === "symbol" ? "other" : kind].push(row.path)
      continue
    }
    if (!families.has(family)) families.set(family, [])
    families.get(family).push(row)
  }
  const effect = new Map(result.rows.map(row => [row.path, row.effect.status]))
  const counts = () => ({ needsReview: 0, followUp: 0, bound: 0, notExposed: 0 })
  const totals = { rows: result.rows.length, modules: pages.module.length, guides: pages.guide.length, external: pages.external.length,
    symbolRows: 0, families: families.size, rowsNeedingPage: 0, evidence: { bound: 0, partial: 0, notExposed: 0, unassessed: 0 },
    declarations: { ...Object.fromEntries(lanes.map(lane => [lane, counts()])), blocked: 0 }, uncertainRows: 0 }
  const summaries = []
  for (const [family, rows] of families) {
    const { declarations, uncertain, candidatesOnPagesOutsideFamily } = familyDeclarations(result, doccDir, rows, page => familyOf(page) === family)
    const needsPage = rows.filter(row => row.docc.status === "unfetched").map(row => row.path)
    const partialPaths = rows.filter(row => row.effect.status === "partial").map(row => row.path)
    const byLane = Object.fromEntries(lanes.map(lane => [lane, { needsReview: [], followUp: [], bound: [], notExposed: [] }]))
    const blocked = []
    for (const declaration of declarations) {
      const { lane, shared, byTarget } = availability(declaration)
      const pathEvidence = declaration.applePaths.map(path => ({ path, status: effect.get(path) }))
      // A group page lists several overloads, so its evidence settles none of them.
      const own = declaration.basis === "overload-group-id" ? "unassessed" : effect.get(declaration.page) ?? "unassessed"
      if (!lane) {
        blocked.push({ usr: declaration.usr, page: declaration.page, reasons: [...shared, ...Object.values(byTarget).flat()], pathEvidence })
        continue
      }
      const review = own === "bound" || own === "notExposed" ? own : own === "partial" ? "followUp" : "needsReview"
      const notReadyOn = Object.fromEntries(Object.entries(byTarget).filter(([, reasons]) => reasons.length))
      byLane[lane][review].push({ ...declaration, ownEvidence: own, pathEvidence, ...(lane === "both" ? {} : { notReadyOn }) })
    }
    const evidence = { bound: 0, partial: 0, notExposed: 0, unassessed: 0 }
    for (const row of rows) evidence[row.effect.status]++
    for (const key of Object.keys(evidence)) totals.evidence[key] += evidence[key]
    const laneCounts = Object.fromEntries(lanes.map(lane => [lane,
      Object.fromEntries(Object.entries(byLane[lane]).map(([review, items]) => [review, items.length]))]))
    for (const lane of lanes) for (const review of Object.keys(laneCounts[lane])) totals.declarations[lane][review] += laneCounts[lane][review]
    totals.declarations.blocked += blocked.length
    totals.symbolRows += rows.length
    totals.rowsNeedingPage += needsPage.length
    totals.uncertainRows += uncertain.length
    summaries.push({ family, rows: rows.length, evidence, partialPaths, needsPage: needsPage.length, lanes: laneCounts,
      blocked: blocked.length, uncertain: uncertain.length,
      detail: { byLane, blocked, uncertain, needsPage, candidatesOnPagesOutsideFamily } })
  }
  // Within a lane, batches are whole families, so no two share an Apple path.
  // Lanes split one family's declarations by target, so they can share paths.
  const batchesFor = lane => summaries
    .filter(s => s.lanes[lane].needsReview + s.lanes[lane].followUp > 0)
    .sort((a, b) => b.lanes[lane].needsReview - a.lanes[lane].needsReview || b.lanes[lane].followUp - a.lanes[lane].followUp
      || a.needsPage - b.needsPage || compare(a.family, b.family))
    .slice(0, batchCount)
    .map(({ family, partialPaths, detail }) => ({
      family, needsReview: detail.byLane[lane].needsReview, followUp: detail.byLane[lane].followUp,
      bound: detail.byLane[lane].bound.map(d => ({ usr: d.usr, page: d.page })),
      notExposed: detail.byLane[lane].notExposed.map(d => ({ usr: d.usr, page: d.page })), partialPaths,
      ...(lane === "both" ? { blocked: detail.blocked, uncertain: detail.uncertain,
        candidatesOnPagesOutsideFamily: detail.candidatesOnPagesOutsideFamily, needsPage: detail.needsPage } : {}),
    }))
  summaries.sort((a, b) => compare(a.family, b.family))
  return {
    schema: "effect-swiftui/work-queue@3", targets,
    rules: {
      family: "View members by name below /documentation/swiftui/view; otherwise the top-level page below the module",
      lanes: "both: DocC identity listed in the SDK inventory, documented on every target at or before its version, not deprecated or beta. macOS or iOS: the same on that target only; notReadyOn gives the other target's reasons. Not a claim of Effect support.",
      review: "bound or followUp (partial) only from evidence on the declaration's own page (exact or member page). Evidence on an overload-group page or another listing page stays in pathEvidence and leaves the declaration needsReview. notExposed is a reviewed decision not to bind, with Apple's reason; it stays listed, is neither bound nor work, and never selects a batch.",
      order: "per lane: most needsReview, then most followUp, then fewest uncached pages, then family path",
    },
    totals, lanes: Object.fromEntries(lanes.map(lane => [lane, batchesFor(lane)])),
    families: summaries.map(({ detail, ...summary }) => summary),
    pages,
  }
}

// A lexical inventory, not a conformance check. View includes non-modifier
// members and constrained extensions: keep them until reviewed, not as support.
function buttonScope(top, member) {
  if (top === "button") return "button"
  if (top === "buttonrole") return "role"
  if (top === "view" && member) return "inheritedView"
  if ((top.endsWith("buttonstyle") && !top.endsWith("menubuttonstyle")) ||
      ["buttonstyleconfiguration", "primitivebuttonstyleconfiguration"].includes(top)) return "styles"
  if (["controlsize", "buttonbordershape", "buttonsizing", "buttonrepeatbehavior"].includes(top)) return "controlOptions"
  return null
}

function buttonInventory(result, sdk) {
  const groups = Object.fromEntries(["button", "role", "styles", "controlOptions", "inheritedView"].map(name =>
    [name, { pages: [], sdkWithoutCandidatePage: [] }]))
  const owners = pageOwners(result.rows)
  const candidates = new Set()
  for (const row of result.rows) {
    const [, docs, module, top, member] = row.path.split("/")
    if (docs !== "documentation" || module !== "swiftui" || !top) continue
    const scope = buttonScope(top, member)
    if (!scope) continue
    for (const c of row.candidates) candidates.add(c.usr)
    const { reasons } = settle(row, owners)
    groups[scope].pages.push({ path: row.path, type: row.type, flags: row.flags, match: row.match,
      candidates: row.candidates, docc: row.docc, uncertain: reasons, pathEvidence: row.effect })
  }
  // SDK exports can contain members that aren't in Apple's navigation index.
  // Preserve these USRs/platforms too; do not fabricate an Apple URL for them.
  for (const entries of indexSymbols(sdk, []).values()) for (const { usr, path, kind, platforms } of entries.values()) {
    if (moduleName(usr) !== "swiftui" || candidates.has(usr)) continue
    const [top, member] = path.toLowerCase().split(".")
    const scope = buttonScope(top, member)
    if (scope) groups[scope].sdkWithoutCandidatePage.push({ usr, path, kind, platforms: [...platforms].sort() })
  }
  const counts = {}
  for (const [name, group] of Object.entries(groups)) {
    group.sdkWithoutCandidatePage.sort((a, b) => compare(a.usr, b.usr))
    const listedUsrs = new Set(group.pages.flatMap(({ docc }) => [...(docc.symbols ?? []), ...(docc.declarations ?? [])]
      .filter(d => d.listed && !d.usr.endsWith(overloadGroup)).map(d => d.usr)))
    counts[name] = { pages: group.pages.length, resolvedDeclarations: listedUsrs.size,
      uncertainPages: group.pages.filter(p => p.uncertain.length).length,
      citedPages: group.pages.filter(p => p.pathEvidence.status !== "unassessed").length,
      sdkWithoutCandidatePage: group.sdkWithoutCandidatePage.length }
  }
  return { schema: "effect-swiftui/button-inventory@1", counts, groups }
}

const usage = `Usage:
  node scripts/swiftui-catalog.mjs <apple-index.json> <coverage.json> <coverage_overlays.json> <effect-evidence.json> [docc-dir]
  node scripts/swiftui-catalog.mjs audit <apple-index.json> <coverage.json> <coverage_overlays.json> <docc-dir> [--expect <audit.json>] [--family <path-prefix>]
  node scripts/swiftui-catalog.mjs queue <apple-index.json> <coverage.json> <coverage_overlays.json> <effect-evidence.json> <docc-dir> [--batches <n>] [--expect <queue.json>]
  node scripts/swiftui-catalog.mjs button <apple-index.json> <coverage.json> <coverage_overlays.json> <effect-evidence.json> <docc-dir> [--expect <button-inventory.json>]
  node scripts/swiftui-catalog.mjs fetch-docc <docc-dir> --limit <1-${maxFetch}> [--members] [--base-url <url>] (<path>... | --catalog <catalog.json> --match <match>...)`

try {
  if (process.argv[2] === "fetch-docc") {
    const { values, positionals } = parseArgs({
      args: process.argv.slice(3), allowPositionals: true,
      options: {
        limit: { type: "string" }, members: { type: "boolean", default: false },
        "base-url": { type: "string", default: "https://developer.apple.com" },
        catalog: { type: "string" }, match: { type: "string", multiple: true, default: [] },
      },
    })
    const [dir, ...paths] = positionals
    const limit = Number(values.limit)
    if (!dir || !Number.isInteger(limit) || limit < 1 || limit > maxFetch) throw new Error(usage)
    if (!values.catalog !== !values.match.length || (values.catalog && paths.length) || (!values.catalog && !paths.length)) {
      throw new Error(usage)
    }
    if (values.catalog) {
      const rows = JSON.parse(readFileSync(values.catalog, "utf8")).rows
      paths.push(...rows.filter(row => values.match.includes(row.match) && row.path.startsWith("/documentation/")).map(row => row.path))
    }
    const report = await fetchPages(dir, paths, { limit, members: values.members, baseURL: values["base-url"] })
    console.log(JSON.stringify(report, null, 2))
    if (report.failed.length) process.exitCode = 1
  } else if (process.argv[2] === "audit") {
    // Offline: reads only the given files and the DocC cache.
    const { values, positionals } = parseArgs({
      args: process.argv.slice(3), allowPositionals: true,
      options: { expect: { type: "string" }, family: { type: "string" } },
    })
    if (positionals.length !== 4) throw new Error(usage)
    const [apple, coverage, overlays, doccDir] = positionals
    if (!existsSync(doccDir)) throw new Error(`DocC directory does not exist: ${doccDir}`)
    if (values.family !== undefined && !/^\/documentation\/[^/]+\/./.test(values.family)) {
      throw new Error(`--family must be an Apple path prefix below a module, such as /documentation/swiftui/view/frame`)
    }
    const result = catalog(...[apple, coverage, overlays].map(path => JSON.parse(readFileSync(path, "utf8"))), {}, doccDir)
    const output = values.family === undefined ? audit(result) : familyExport(result, doccDir, values.family)
    // Hash after every read, so the digest covers exactly what was used.
    const pinned = provenance({ apple, coverage, overlays })
    if (values.expect) checkProvenance(pinned, values.expect)
    console.log(JSON.stringify({ schema: output.schema, provenance: pinned, ...output }))
  } else if (process.argv[2] === "button") {
    const { values, positionals } = parseArgs({ args: process.argv.slice(3), allowPositionals: true,
      options: { expect: { type: "string" } } })
    if (positionals.length !== 5) throw new Error(usage)
    const [apple, coverage, overlays, evidence, doccDir] = positionals
    if (!existsSync(doccDir)) throw new Error(`DocC directory does not exist: ${doccDir}`)
    const [index, base, extra, citations] = [apple, coverage, overlays, evidence].map(path => JSON.parse(readFileSync(path, "utf8")))
    const inventory = buttonInventory(catalog(index, base, extra, citations, doccDir), [...base, ...extra])
    const pinned = provenance({ apple, coverage, overlays, evidence })
    const inventorySha256 = sha256(JSON.stringify(inventory))
    if (values.expect) {
      checkProvenance(pinned, values.expect)
      if (JSON.parse(readFileSync(values.expect, "utf8")).inventorySha256 !== inventorySha256) throw new Error("Button inventory changed")
    }
    console.log(JSON.stringify({ ...inventory, provenance: pinned, inventorySha256 }))
  } else if (process.argv[2] === "queue") {
    // Offline: reads only the given files and the DocC cache.
    const { values, positionals } = parseArgs({
      args: process.argv.slice(3), allowPositionals: true,
      options: { expect: { type: "string" }, batches: { type: "string", default: "8" } },
    })
    const batches = Number(values.batches)
    if (positionals.length !== 5 || !Number.isInteger(batches) || batches < 1 || batches > 100) throw new Error(usage)
    const [apple, coverage, overlays, evidence, doccDir] = positionals
    if (!existsSync(doccDir)) throw new Error(`DocC directory does not exist: ${doccDir}`)
    const result = catalog(...[apple, coverage, overlays, evidence].map(path => JSON.parse(readFileSync(path, "utf8"))), doccDir)
    const output = workQueue(result, doccDir, batches)
    const pinned = provenance({ apple, coverage, overlays, evidence })
    if (values.expect) checkProvenance(pinned, values.expect)
    console.log(JSON.stringify({ schema: output.schema, provenance: pinned, ...output }))
  } else {
    const paths = process.argv.slice(2)
    if (paths.length !== 4 && paths.length !== 5) throw new Error(usage)
    const [doccDir] = paths.splice(4)
    if (doccDir && !existsSync(doccDir)) throw new Error(`DocC directory does not exist: ${doccDir}`)
    console.log(JSON.stringify(catalog(...paths.map(path => JSON.parse(readFileSync(path, "utf8"))), doccDir), null, 2))
  }
} catch (error) {
  console.error(error.message)
  process.exitCode = 1
}
