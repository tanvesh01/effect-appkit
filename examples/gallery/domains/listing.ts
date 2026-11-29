import * as Schema from "effect/Schema"
import { domainTlds, type Domain } from "./catalog.js"

export const Sort = Schema.Literals(["Relevance", "Length", "Alphabetical", "PriceAscending", "PriceDescending"])
export type Sort = typeof Sort.Type
export const sortOptions: readonly { value: Sort; title: string }[] = [
  { value: "Relevance", title: "Relevance" }, { value: "Length", title: "Length" },
  { value: "Alphabetical", title: "Alphabetical" }, { value: "PriceAscending", title: "Price: Low to High" },
  { value: "PriceDescending", title: "Price: High to Low" }
]
const alphabetical = [...domainTlds].sort()
const byLength = [...alphabetical].sort((a, b) => a.length - b.length)
export const tldOptions = [{ value: "All", title: "All extensions" }, ...alphabetical.map(tld => ({ value: tld, title: `.${tld}` }))]
export const topRange = { offset: 0, limit: 4 }
export const catalogRange = { offset: 0, limit: domainTlds.length }
const pageSize = 60
const pages = new Map(domainTlds.map((tld, index) => [tld, Math.floor(index / pageSize)]))
export const rangeOfPage = (page: number) => {
  const offset = page === 0 ? topRange.limit : page * pageSize
  return { offset, limit: Math.min((page + 1) * pageSize, domainTlds.length) - offset }
}
export const rowHeight = 34
export const viewportHeight = 148
export const visibleRows = Math.ceil(viewportHeight / rowHeight) + 1

const candidates = (tld: string, sort: Sort): readonly string[] =>
  tld !== "All" ? [tld] : sort === "Length" ? byLength : sort === "Alphabetical" ? alphabetical : domainTlds

export const needsCatalog = (availableOnly: boolean, sort: Sort) =>
  availableOnly || sort === "PriceAscending" || sort === "PriceDescending"

// Match the web sample's prefetch margin in result order, not catalog order: an
// alphabetized page can contain extensions from several distinct backend ranges.
export function pagesNear(first: number, tld: string, sort: Sort, previous: readonly number[]) {
  const order = candidates(tld, sort)
  const result = new Set(previous)
  for (let i = Math.max(0, first - 12); i < Math.min(order.length, first + visibleRows + 12); i++) {
    const page = pages.get(order[i]!)
    if (page !== undefined) result.add(page)
  }
  return result.size === previous.length ? previous : [...result].sort((a, b) => a - b)
}

export function matchingTlds(tld: string, availableOnly: boolean, sort: Sort, lookup: (tld: string) => Domain | undefined) {
  let order = candidates(tld, sort)
  if (availableOnly) order = order.filter(tld => lookup(tld)?._tag !== "Unavailable")
  if (sort !== "PriceAscending" && sort !== "PriceDescending") return order
  const rank = (domain: Domain | undefined) => domain === undefined ? 2 : domain._tag === "Unavailable" ? 1 : 0
  return [...order].sort((a, b) => {
    const left = lookup(a), right = lookup(b)
    if (left?._tag !== "Available" || right?._tag !== "Available") return rank(left) - rank(right)
    return sort === "PriceAscending" ? left.price - right.price : right.price - left.price
  })
}

export const usd = (amount: number) => `$${amount.toFixed(2)}`
