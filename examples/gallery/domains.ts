import "effect-appkit/runtime"
import { Command, Component, Route, Router, UiSchema } from "@effect/ui"
import { Effect, Layer, Schema } from "effect"
import * as AsyncResult from "effect/reactivity/AsyncResult"
import { component, Focus, ref, start } from "effect-appkit"
import { routerLayer } from "effect-appkit/services"
import { AvailableDomain, Domains, domainTlds, labelOf, SearchDomains, type Domain } from "./domains/catalog.js"
import { catalogRange, matchingTlds, needsCatalog, pagesNear, rangeOfPage, rowHeight, Sort, sortOptions, tldOptions,
  topRange, usd, viewportHeight, visibleRows } from "./domains/listing.js"
import { failedSearchMessage, invalidQueryMessage, searchState } from "./domains/search.js"

const Routes = Route.union({ Search: Route.make("/", { search: { q: Schema.optional(Schema.String) } }), NotFound: Route.make("/*") })
const home = Routes.Search({ search: {} })
const queryOf = (route: typeof Routes.Type) => route._tag === "Search" ? route.search.q ?? "" : ""
const links = [
  { id: "pricing", title: "Vercel pricing ↗", href: "https://vercel.com/domains/pricing" },
  { id: "source", title: "View upstream source ↗", href: "https://github.com/Effect-TS/ui/tree/dec1ca9/examples/domains" }
]
const searchField = ref("domain-search")
const focusSearch = Focus.make({ ref: searchField }).pipe(Command.asNoop)
const Retry = Command.make("Domains/Retry", { args: {} }, () => SearchDomains.invalidate().pipe(Effect.as(Component.noop)))
const Model = Schema.Struct({
  route: Routes, query: Schema.String, tld: Schema.String, availableOnly: Schema.Boolean, sort: Sort,
  first: Schema.Int, pages: Schema.Array(Schema.Int), catalog: Schema.Boolean, cart: Schema.Array(AvailableDomain)
})
type Model = typeof Model.Type
const Msg = UiSchema.TaggedEnum({
  Route: { route: Routes }, Edit: { value: Schema.String }, Clear: {}, NewSearch: {}, Back: {}, Forward: {},
  Example: { label: Schema.String }, Retry: {}, Scroll: { first: Schema.Int }, Extension: { value: Schema.String },
  OpenLink: { id: Schema.String },
  Available: { value: Schema.Boolean }, Sort: { value: Sort }, Add: { domain: AvailableDomain }, Remove: { name: Schema.String }
})

function withViewport(model: Model): Model {
  if (model.catalog || !labelOf(queryOf(model.route))) return model
  if (needsCatalog(model.availableOnly, model.sort)) return { ...model, catalog: true }
  const pages = pagesNear(model.first, model.tld, model.sort, model.pages)
  return pages === model.pages ? model : { ...model, pages }
}

const Def = component({
  name: "Domains", props: Schema.Struct({ route: Routes }), model: Model, message: Msg,
  queries: {
    top: {
      query: SearchDomains, debounce: "150 millis",
      args: ({ model }) => {
        const label = labelOf(queryOf(model.route))
        return label === undefined ? undefined : { label, ...topRange }
      }
    },
    ranges: {
      queryMany: SearchDomains,
      args: ({ model, queries }) => {
        const label = labelOf(queryOf(model.route))
        if (label === undefined || !AsyncResult.isSuccess(queries.top)) return []
        return model.catalog ? [{ label, ...catalogRange }] : model.pages.map(page => ({ label, ...rangeOfPage(page) }))
      }
    }
  }
})

const Cart = Def.fragment((h, model: Model) => {
  const total = model.cart.reduce((sum, domain) => sum + domain.price, 0)
  const caption = h.label.prop("textStyle", { font: "caption", color: "secondary", wrap: true })
  return h.sheet.prop("controlStyle", model.cart.length ? "glassProminent" : "glass").prop("title", `Cart (${model.cart.length})`).children(
    h.stack.prop("padding", 16).prop("size", { width: 385 }).prop("spacing", 12).prop("alignment", "fill").children(
      h.label.prop("value", "Your cart").prop("textStyle", { font: "display" }),
      model.cart.length === 0 ? caption.prop("value", "Your next idea starts with a name. Search for a domain to add it here.") :
        h.scroll.prop("size", { height: 150 }).children(...model.cart.map(domain => h.row.key(domain.name).children(
          h.stack.prop("spacing", 2).children(h.label.prop("value", domain.name).prop("size", { width: 180 }),
            caption.prop("value", `Renews at ${usd(domain.renewalPrice)} for 1 year`)),
          h.label.prop("value", usd(domain.price)), h.button.prop("controlStyle", "glass").prop("title", "Remove").prop("accessibilityLabel", `Remove ${domain.name}`)
            .on("press", Msg.Remove({ name: domain.name }))))),
      h.label.prop("value", `Registration total   ${usd(total)}`).prop("textStyle", { font: "headline" }),
      caption.prop("value", "Demo cart with sample prices and availability. No domains are reserved. No purchases are made.")))
})

const DomainAction = Def.fragment((h, model: Model, name: string, domain: Domain | undefined, featured = false) => {
  if (domain === undefined || domain._tag === "Unavailable") {
    return h.label.prop("value", domain === undefined ? "Checking…" : "Not available").prop("textStyle", { font: "caption", color: "secondary" })
  }
  const inCart = model.cart.some(item => item.name === name)
  return h.button.prop("controlStyle", featured && !inCart ? "glassProminent" : "glass").prop("title", `${inCart ? "Remove" : "Add"} · ${usd(domain.price)}`)
    .prop("accessibilityLabel", `${inCart ? "Remove" : "Add"} ${name} ${inCart ? "from" : "to"} cart`)
    .prop("accessibilityHelp", `Renews at ${usd(domain.renewalPrice)} for 1 year.`)
    .on("press", inCart ? Msg.Remove({ name }) : Msg.Add({ domain }))
})

const Results = Def.fragment((h, model: Model) => {
  const search = searchState(queryOf(model.route), h.queries.top, h.queries.ranges)
  const heading = h.label.prop("textStyle", { font: "headline" })
  const caption = h.label.prop("textStyle", { font: "caption", color: "secondary", wrap: true })
  const button = h.button.prop("controlStyle", "glass")
  const eyebrow = h.label.prop("textStyle", { font: "eyebrow", color: "accent" })
  if (search._tag === "Idle") return h.stack.prop("spacing", 10).prop("alignment", "leading").children(
    eyebrow.prop("value", "DISCOVERY"),
    h.label.prop("value", "Begin your search").prop("textStyle", { font: "title" }),
    h.label.prop("value", `Explore sample prices and availability across ${domainTlds.length} extensions.`).prop("textStyle", { wrap: true }),
    h.row.prop("spacing", 8).children(caption.prop("value", "Try a name"), ...["effect", "github", "foldkit"].map((label, index) =>
      button.key(label).prop("controlStyle", index === 0 ? "glassProminent" : "glass").prop("title", label).on("press", Msg.Example({ label })))))
  if (search._tag === "Invalid" || search._tag === "Failed") return h.stack.prop("spacing", 10).children(
    heading.prop("value", "Let’s try that again"),
    h.label.prop("value", search._tag === "Invalid" ? invalidQueryMessage : failedSearchMessage).prop("textStyle", { color: "red", wrap: true }),
    button.prop("controlStyle", "glassProminent").prop("title", "Try again").on("press", Msg.Retry()))

  const label = labelOf(queryOf(model.route))!
  const checked = search._tag === "Ready" ? search.domains : undefined
  const lookup = (tld: string) => checked?.get(`${label}.${tld}`)
  const order = matchingTlds(model.tld, model.availableOnly, model.sort, lookup)
  const dataset = JSON.stringify([label, model.tld, model.availableOnly, model.sort])
  const first = Math.min(model.first, Math.max(0, order.length - visibleRows))
  const from = Math.max(0, first - 2), to = Math.min(order.length, first + visibleRows + 2)
  const retry = search._tag === "Ready" && search.failed && !search.loading
  return h.stack.prop("alignment", "fill").prop("spacing", 8).children(
    eyebrow.prop("value", "TOP RESULTS"),
    h.grid.prop("columns", topRange.limit).prop("spacing", 10).children(...domainTlds.slice(0, topRange.limit).map((tld, index) => {
      const name = `${label}.${tld}`
      return h.stack.key(tld).prop("spacing", 6).children(
        heading.prop("value", name).prop("size", { width: 132 }), DomainAction(h, model, name, lookup(tld), index === 0))
    })),
    h.row.prop("spacing", 8).children(heading.prop("value", "All results"),
      h.picker.prop("controlStyle", "glass").prop("accessibilityLabel", "Filter by extension").prop("size", { width: 145 }).prop("options", tldOptions)
        .prop("value", model.tld).on("change", value => Msg.Extension({ value })),
      h.checkbox.prop("controlStyle", "glass").prop("title", "Available only").prop("checked", model.availableOnly).on("change", value => Msg.Available({ value })),
      h.picker.prop("controlStyle", "glass").prop("accessibilityLabel", "Sort results").prop("options", sortOptions).prop("value", model.sort)
        .on("change", value => Schema.is(Sort)(value) ? Msg.Sort({ value }) : undefined)),
    order.length === 0 ? caption.prop("value", "No domains match your filters. Try another extension or show all domains.") :
      h.scroll.key(dataset).prop("accessibilityLabel", "All domain results").prop("size", { height: viewportHeight }).on("scroll", ({ y }) => {
        const first = Math.floor(Math.max(0, y) / rowHeight)
        return first === model.first ? undefined : Msg.Scroll({ first })
      }).children(h.stack.prop("alignment", "fill").prop("spacing", 0).children(
        h.stack.key("before").prop("size", { height: from * rowHeight }),
        ...order.slice(from, to).map(tld => {
          const name = `${label}.${tld}`, domain = lookup(tld)
          return h.row.key(tld).prop("size", { height: rowHeight }).prop("spacing", 12).children(
            h.label.prop("value", name).prop("size", { width: 230 }),
            caption.prop("value", domain?._tag === "Available" ? `Renews at ${usd(domain.renewalPrice)} / year` : "").prop("size", { width: 140 }),
            DomainAction(h, model, name, domain))
        }),
        h.stack.key("after").prop("size", { height: (order.length - to) * rowHeight }))),
    retry && h.row.children(h.label.prop("value", failedSearchMessage), button.prop("title", "Try again").on("press", Msg.Retry())),
    caption.prop("value", checked === undefined ? "Checking availability and prices…" :
      `${checked.size < domainTlds.length ? `${checked.size} of ${domainTlds.length} domains checked` : `${order.length} domains`} · Registration prices in USD`))
})

const App = Def.make({
  init: ({ props }) => withViewport({ route: props.route, query: queryOf(props.route), tld: "All", availableOnly: false,
    sort: "Relevance", first: 0, pages: [], catalog: false, cart: [] }),
  update: {
    Route: ({ model }, { route }) => {
      const query = queryOf(route), next = { ...model, route, query }
      return labelOf(queryOf(model.route)) === labelOf(query) ? next : withViewport({ ...next, first: 0, pages: [], catalog: false })
    },
    Edit: ($, { value }) => $.model.route._tag !== "Search" ? $.model : $.evolve({ query: value }).run(
      Router.patchSearch(Routes, $.model.route, { q: value || undefined }).pipe(Command.asNoop)),
    Clear: $ => $.model.route._tag !== "Search" ? $.model : $.evolve({ query: "" }).run(
      Router.patchSearch(Routes, $.model.route, { q: undefined }, { scroll: true }).pipe(Command.asNoop), focusSearch),
    NewSearch: $ => $.run(Router.push(Routes, home).pipe(Command.asNoop), focusSearch),
    Example: ($, { label }) => $.run(Router.push(Routes, Routes.Search({ search: { q: label } })).pipe(Command.asNoop)),
    OpenLink: ($, { id }) => {
      const link = links.find(item => item.id === id)
      return link ? $.run(Router.Load.make({ href: link.href }).pipe(Command.asNoop)) : $.model
    },
    Back: $ => $.run(Router.Back.make({}).pipe(Command.asNoop)), Forward: $ => $.run(Router.Forward.make({}).pipe(Command.asNoop)),
    Retry: $ => labelOf(queryOf($.model.route)) ? $.run(Retry.make({}), focusSearch) : $.run(focusSearch),
    Scroll: ({ model }, { first }) => withViewport({ ...model, first }),
    Extension: ({ model }, { value }) => withViewport({ ...model, tld: value, first: 0 }),
    Available: ({ model }, { value }) => withViewport({ ...model, availableOnly: value, first: 0 }),
    Sort: ({ model }, { value }) => withViewport({ ...model, sort: value, first: 0 }),
    Add: ({ model }, { domain }) => model.cart.some(item => item.name === domain.name) ? model : { ...model, cart: [...model.cart, domain] },
    Remove: ({ model }, { name }) => ({ ...model, cart: model.cart.filter(item => item.name !== name) })
  },
  subscriptions: ({ model }) => [Router.subscription(Routes, model.route, route => Msg.Route({ route }))],
  view: (h, model) => {
    const button = h.button.prop("controlStyle", "glass")
    const title = h.label.prop("textStyle", { font: "display", wrap: true })
    const eyebrow = h.label.prop("textStyle", { font: "eyebrow", color: "accent" })
    return h.stack.prop("padding", 22).prop("spacing", 16).prop("alignment", "fill").children(
      h.row.prop("spacing", 8).children(
        h.image.prop("source", { symbol: "globe", description: "Domain catalog" }).prop("size", { width: 21, height: 21 }),
        eyebrow.prop("value", "DOMAINS  /  CATALOG")),
      h.row.prop("spacing", 8).children(button.prop("title", "Back").on("press", Msg.Back()),
        button.prop("title", "Forward").on("press", Msg.Forward()), button.prop("title", "New search").on("press", Msg.NewSearch()),
        Cart(h, model), h.menuButton.prop("controlStyle", "glass").prop("title", "Resources").prop("items", links).on("action", id => Msg.OpenLink({ id })),
        h.label.prop("value", Routes.print(model.route)).prop("size", { width: 168 }).prop("textStyle", { font: "monospaced", color: "secondary" })),
      model.route._tag === "NotFound" ? h.stack.prop("spacing", 10).children(
        title.prop("value", "404 — Page Not Found"), h.label.prop("value", `The path “${Routes.printPath(model.route)}” was not found.`),
        button.prop("controlStyle", "glassProminent").prop("title", "Back to Domains").on("press", Msg.NewSearch())) :
        h.stack.prop("spacing", 16).prop("alignment", "fill").children(
          title.prop("value", "Find a domain for your next idea"),
          h.row.children(h.searchField.ref(searchField).prop("controlStyle", "glass").prop("size", { width: 340 }).prop("accessibilityLabel", "Search domains")
            .prop("placeholder", "Search for a domain").prop("focused", true).prop("value", model.query).on("edit", ({ value }) => Msg.Edit({ value })),
            button.prop("title", "Clear").prop("keyboardShortcut", { key: "escape" }).on("press", Msg.Clear())),
          Results(h, model)))
  },
})

start(App, Router.props(Routes), {
  layer: Layer.merge(routerLayer(Routes), SearchDomains.layer.pipe(Layer.provide(Domains.layerSample)))
})
