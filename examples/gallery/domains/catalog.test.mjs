import { test } from "node:test"
import assert from "node:assert/strict"
import { Cause, Effect } from "effect"
import * as AsyncResult from "effect/reactivity/AsyncResult"
import { Domains, SearchUnavailable, labelOf } from "./catalog.ts"
import { catalogRange, matchingTlds, pagesNear, rangeOfPage, topRange } from "./listing.ts"
import { searchState } from "./search.ts"

const search = (label, range) => Effect.runSync(Domains.use(domains => domains.search({ label, ...range })).pipe(Effect.provide(Domains.layerSample)))

test("effect: debounce state → four top matches → sixty unique first-page matches", () => {
  assert.equal(labelOf("https://Effect.dev/path"), "effect")
  const pending = AsyncResult.initial(true)
  assert.equal(searchState("", pending, [])._tag, "Idle")
  assert.equal(searchState("not a domain!", pending, [])._tag, "Invalid")
  assert.equal(searchState("effect", pending, [])._tag, "Loading")
  const top = AsyncResult.success(search("effect", topRange))
  const partial = searchState("effect", top, [{ result: pending }])
  assert.equal(partial.loading, true)
  assert.equal(partial.domains.size, 4)
  assert.equal(partial.domains.get("effect.com").price, 12)
  assert.equal(searchState("effect", top, [{ result: AsyncResult.success(search("effect", rangeOfPage(0))) }]).domains.size, 60)
  assert.deepEqual(pagesNear(299, "All", "Relevance", [0]), [0, 4, 5])
  const failure = AsyncResult.failure(Cause.fail(new SearchUnavailable()))
  assert.equal(searchState("effect", failure, [])._tag, "Failed")
  assert.equal(searchState("effect", top, [{ result: failure }]).failed, true)
})

test("github: whole-catalog price order, availability and extension filters", () => {
  const rows = search("github", catalogRange)
  const byTld = new Map(rows.map(row => [row.tld, row]))
  const lookup = tld => byTld.get(tld)
  assert.equal(byTld.size, 556)
  assert.equal(lookup("dev")._tag, "Unavailable")
  assert.deepEqual(matchingTlds("com", true, "Relevance", lookup), [])
  assert.deepEqual(matchingTlds("All", false, "PriceAscending", lookup).slice(-2), ["com", "dev"])
  assert.equal(matchingTlds("All", true, "PriceDescending", lookup)[0], "ai")
})
