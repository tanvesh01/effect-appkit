import "effect-appkit/runtime"
import { Command, Query, Route, Router, UiSchema } from "@effect/ui"
import { component, start } from "effect-appkit"
import { routerLayer } from "effect-appkit/services"
import { Effect, Layer, Option, Schema } from "effect"
import * as AsyncResult from "effect/reactivity/AsyncResult"

// https://github.com/Effect-TS/ui/tree/dec1ca9/examples/routing (including src/App.play.test.ts)
const Routes = Route.union({
  Home: Route.make("/"), Nested: Route.make("/nested/route/is/very/nested"),
  People: Route.make("/people", { search: { searchText: Schema.String.pipe(Schema.withDecodingDefaultKey(Effect.succeed(""))) } }),
  Person: Route.make("/people/:personId", { params: { personId: Schema.Int } }),
  FilesIndex: Route.make("/files"), Files: Route.make("/files/*"), NotFound: Route.make("/*")
})
type Page = typeof Routes.Type
const destinations = [
  { id: "/", title: "Home" }, { id: "/people", title: "People" }, { id: "/files", title: "Files" },
  { id: "/nested/route/is/very/nested", title: "Nested" }
]
const Person = Schema.Struct({ id: Schema.Int, name: Schema.String, role: Schema.String })
const people = [
  { id: 1, name: "Alice Johnson", role: "Designer" }, { id: 2, name: "Bob Smith", role: "Developer" },
  { id: 3, name: "Carol Davis", role: "Manager" }, { id: 4, name: "David Wilson", role: "Developer" },
  { id: 5, name: "Eva Brown", role: "Designer" }
]
class SearchPeople extends Query.Service<SearchPeople>()("routing/SearchPeople", {
  args: { searchText: Schema.String }, success: Schema.Array(Person), staleTime: "Infinity"
}) {
  static readonly layer = this.toLayer(({ searchText }) => Effect.sleep("300 millis").pipe(Effect.map(() => {
    const term = searchText.toLowerCase()
    return people.filter(p => p.name.toLowerCase().includes(term) || p.role.toLowerCase().includes(term))
  })))
}

type Entry = { name: string; contents: number | readonly Entry[] }
const files: readonly Entry[] = [
  { name: "documents", contents: [
    { name: "resume.pdf", contents: 48_230 },
    { name: "taxes", contents: [{ name: "2024.pdf", contents: 182_400 }, { name: "2025.pdf", contents: 196_812 }] }
  ] },
  { name: "photos", contents: [{ name: "vacation", contents: [
    { name: "beach.jpg", contents: 2_348_100 }, { name: "sunset.jpg", contents: 1_982_450 }
  ] }] },
  { name: "notes.txt", contents: 1_204 }
]
function contentsOf(path: readonly string[]): Entry["contents"] | undefined {
  let contents: Entry["contents"] | undefined = files
  for (const segment of path) {
    if (contents === undefined || typeof contents === "number") return undefined
    contents = contents.find((entry: Entry) => entry.name === segment)?.contents
  }
  return contents
}
function detail(contents: Entry["contents"]) {
  if (typeof contents !== "number") return `${contents.length} ${contents.length === 1 ? "item" : "items"}`
  return contents < 1024 ? `${contents} B` : contents < 1024 ** 2 ? `${(contents / 1024).toFixed(1)} KB` : `${(contents / 1024 ** 2).toFixed(1)} MB`
}
const titleOf = (page: Page) => Routes.match(page, {
  Home: () => "Routing", Nested: () => "Nested | Routing", People: () => "People | Routing",
  Person: ({ params }) => `Person ${params.personId} | Routing`, FilesIndex: () => "Files | Routing",
  Files: ({ params }) => `${params["*"].split("/").at(-1)} | Files | Routing`, NotFound: () => "NotFound | Routing"
})
const termOf = (page: Page) => page._tag === "People" ? page.search.searchText : ""
const Message = UiSchema.TaggedEnum({
  ChangedRoute: { route: Routes }, Open: { path: Schema.String }, Address: { value: Schema.String },
  SearchInput: { value: Schema.String }, Search: {}, Back: {}, Forward: {}
})
const open = (path: string) => Message.Open({ path })
const App = component({
  name: "Routing", props: Schema.Struct({ route: Routes }), message: Message,
  model: Schema.Struct({ route: Routes, address: Schema.String, search: Schema.String, recent: Schema.Array(Schema.String) }),
  queries: { people: { query: SearchPeople, args: ({ model }) => model.route._tag === "People" ? model.route.search : undefined } }
}).make({
  init: ({ props: { route } }) => ({ route, address: Routes.print(route), search: termOf(route), recent: termOf(route) ? [termOf(route)] : [] }),
  update: {
    ChangedRoute: ({ model }, { route }) => {
      const term = termOf(route)
      return { route, address: Routes.print(route), search: term,
        recent: term ? [term, ...model.recent.filter(t => t !== term)].slice(0, 5) : model.recent }
    },
    Address: ($, { value }) => $.evolve({ address: value }),
    Open: ($, { path }) => {
      const route = Routes.parse(path.startsWith("/") ? path : `/${path}`)
      if (Option.isNone(route)) return $.model
      return $.evolve({ address: Routes.print(route.value) }).run(Router.push(Routes, route.value).pipe(Command.asNoop))
    },
    Back: $ => $.run(Router.Back.make().pipe(Command.asNoop)), Forward: $ => $.run(Router.Forward.make().pipe(Command.asNoop)),
    SearchInput: ($, { value }) => $.evolve({ search: value }),
    Search: $ => $.model.route._tag !== "People" ? $.model : $.run(Router.patchSearch(Routes, $.model.route,
      { searchText: $.model.search }, { history: "push" }).pipe(Command.asNoop))
  },
  subscriptions: ({ model }) => [Router.subscription(Routes, model.route, route => Message.ChangedRoute({ route }))],
  view: (h, model) => {
    const route = model.route
    const title = h.label.prop("textStyle", { font: "display", wrap: true })
    const body = h.label.prop("textStyle", { wrap: true })
    const caption = h.label.prop("textStyle", { font: "caption", color: "secondary", wrap: true })
    const eyebrow = h.label.prop("textStyle", { font: "eyebrow", color: "accent" })
    const column = h.stack.prop("alignment", "leading").prop("spacing", 12)
    const button = h.button.prop("controlStyle", "glass")
    const link = (name: string, path: string, primary = false) => button.prop("controlStyle", primary ? "glassProminent" : "glass")
      .prop("title", name).on("press", open(path))
    const filePage = (path: string[]) => {
      const contents = contentsOf(path)
      const prefix = ["/files", ...path].join("/")
      return column.children(
        path.length > 0 && h.row.prop("spacing", 4).children(link("Files", "/files"), ...path.map((segment, index) =>
          index === path.length - 1 ? caption.prop("value", ` / ${segment}`) : link(segment, `/files/${path.slice(0, index + 1).join("/")}`))),
        title.prop("value", contents === undefined ? "Nothing Here" : path.at(-1) ?? "Files"),
        path.length === 0 && body.prop("value", "Browse the file tree. Each folder and file has its own path under /files."),
        contents === undefined ? column.children(body.prop("value", `No file or directory at "${path.join("/")}".`), link("Back to Files", "/files")) :
          typeof contents === "number" ? body.prop("value", detail(contents)) : column.children(...contents.map(entry =>
            h.row.key(entry.name).prop("spacing", 12).children(link(entry.name, `${prefix}/${entry.name}`), caption.prop("value", detail(entry.contents))))))
    }
    const page = Routes.match(route, {
      Home: () => column.children(title.prop("value", "Welcome Home"),
        body.prop("value", "Choose a destination or open a route by its path. Back and Forward retrace this window’s history."),
        h.row.prop("spacing", 8).children(link("Browse People", "/people", true), link("Explore Files", "/files"), link("Open Nested Route", destinations[3].id))),
      Nested: () => column.children(title.prop("value", "Very Nested Route!"), body.prop("value", "You found the deeply nested route at /nested/route/is/very/nested")),
      People: ({ search: { searchText } }) => {
        const result = h.queries.people
        return column.children(title.prop("value", "People"),
          h.row.children(h.searchField.prop("controlStyle", "glass").prop("accessibilityLabel", "Search people").prop("placeholder", "Search by name or role…")
            .prop("size", { width: 240 }).prop("value", model.search).on("edit", ({ value }) => Message.SearchInput({ value })).on("submit", Message.Search()),
          button.prop("controlStyle", "glassProminent").prop("title", "Search").on("press", Message.Search())),
          model.recent.length > 0 && caption.prop("value", `Recent searches: ${model.recent.join(" · ")}`),
          AsyncResult.isSuccess(result) ? column.children(
            body.prop("value", searchText ? `${result.value.length} ${result.value.length === 1 ? "result" : "results"} for “${searchText}”` : "Click on any person to view their details:"),
            ...result.value.map(p => h.row.key(String(p.id)).children(link(p.name, `/people/${p.id}`), caption.prop("value", p.role)))) : body.prop("value", "Searching…"))
      },
      Person: ({ params: { personId } }) => {
        const person = people.find(p => p.id === personId)
        return column.children(title.prop("value", person?.name ?? "Person Not Found"),
          body.prop("value", person ? `ID: ${person.id}     Role: ${person.role}` : `No person found with ID: ${personId}`), link("Back to People", "/people"))
      },
      FilesIndex: () => filePage([]), Files: ({ params }) => filePage(params["*"].split("/")),
      NotFound: ({ params }) => column.children(title.prop("value", "404 - Page Not Found"),
        body.prop("value", `The path "/${params["*"]}" was not found.`), link("Go Home", "/"))
    })
    const path = Routes.printPath(route)
    const destination = route._tag === "Person" ? "/people" : route._tag === "Files" ? "/files" : path
    return h.desktop.prop("title", titleOf(route)).children(h.stack.prop("alignment", "fill").prop("spacing", 16).prop("padding", 22).children(
      h.row.prop("spacing", 8).children(
        h.image.prop("source", { symbol: "arrow.triangle.branch", description: "Router" }).prop("size", { width: 21, height: 21 }),
        eyebrow.prop("value", "ROUTING  /  PATH EXPLORER")),
      h.row.prop("spacing", 8).children(
        button.prop("title", "Back").on("press", Message.Back()), button.prop("title", "Forward").on("press", Message.Forward()),
        h.textField.prop("controlStyle", "glass").prop("accessibilityLabel", "Route path").prop("value", model.address).prop("size", { minWidth: 250 })
          .on("edit", ({ value }) => Message.Address({ value })).on("submit", value => open(value)), link("Go", model.address, true)),
      h.split.prop("axis", "horizontal").prop("size", { minHeight: 330 }).children(
        h.stack.prop("size", { width: 154 }).prop("padding", 8).prop("spacing", 12).prop("alignment", "fill").children(
          eyebrow.prop("value", "DESTINATIONS"),
          h.list.prop("accessibilityLabel", "Destinations").prop("rows", destinations).prop("selection", destinations.some(d => d.id === destination) ? destination : null)
            .prop("size", { height: 118 }).on("select", id => id ? open(id) : undefined)),
        h.scroll.children(h.stack.prop("padding", 20).prop("alignment", "fill").prop("spacing", 8).children(
          eyebrow.prop("value", `WORKSPACE  /  ${destinations.find(d => d.id === destination)?.title.toUpperCase() ?? "UNKNOWN ROUTE"}`), page)))))
  }
})

start(App, Router.props(Routes), { layer: Layer.mergeAll(routerLayer(Routes), SearchPeople.layer) })
