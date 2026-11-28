import "effect-appkit/runtime"
import { Command, Route, Router, UiSchema, Validation } from "@effect/ui"
import { component, start } from "effect-appkit"
import { keyValueStoreLayer, routerLayer } from "effect-appkit/services"
import { Console, Effect, Layer, Option, Redacted, Schema } from "effect"
import * as KeyValueStore from "effect/persistence/KeyValueStore"

// https://github.com/Effect-TS/ui/tree/dec1ca9/examples/auth (App.play and LoginPage.scene tests).
const Routes = Route.union({ Home: Route.make("/"), Login: Route.make("/login"), Dashboard: Route.make("/dashboard"),
  Settings: Route.make("/settings"), NotFound: Route.make("/*") })
const Public = Routes.subset(["Home", "Login", "NotFound"])
const Private = Routes.subset(["Dashboard", "Settings", "NotFound"])
const Session = Schema.Struct({ userId: Schema.String, email: Schema.String, name: Schema.String })
const Model = UiSchema.TaggedEnum({ LoggedOut: { route: Public }, LoggedIn: { route: Private, session: Session } })
const isPublic = Schema.is(Public), isPrivate = Schema.is(Private)
function guard(route: typeof Routes.Type, session: Option.Option<typeof Session.Type>) {
  return Option.isSome(session)
    ? Model.LoggedIn({ session: session.value, route: isPrivate(route) ? route : Private.Dashboard() })
    : Model.LoggedOut({ route: isPublic(route) ? route : Public.Login() })
}

const Secret = Schema.Redacted(Schema.String)
const Form = Validation.make({
  email: { required: "Email is required", rules: [Validation.Rule.email("Please enter a valid email")] },
  password: { value: Secret, required: "Password is required" }
}, { mode: "onChange" })
const LoginMessage = UiSchema.TaggedEnum({
  Email: { value: Schema.String }, Password: { value: Secret }, Submit: {}, Accepted: { session: Session }, Rejected: {}
})
const LoginEvents = UiSchema.TaggedEnum({ SignedIn: { session: Session } })
const Authenticate = Command.make("auth/Authenticate", { args: { email: Schema.String, password: Secret } }, ({ email, password }) =>
  Effect.sleep("1 second").pipe(Effect.map(() => Redacted.value(password) === "password"
    ? LoginMessage.Accepted({ session: { userId: "1", email, name: email.split("@")[0] } }) : LoginMessage.Rejected())))
const Login = component({
  name: "SignIn", model: Schema.Struct({ form: Form.State, submitting: Schema.Boolean }),
  message: LoginMessage, events: LoginEvents, restore: false
}).make({
  init: () => ({ form: Form.init({ email: "", password: Redacted.make("") }), submitting: false }),
  update: {
    Email: ($, { value }) => $.evolve({ form: form => Form.change(form, "email", value) }),
    Password: ($, { value }) => $.evolve({ form: form => Form.change(form, "password", value) }),
    Submit: $ => {
      if ($.model.submitting) return $.model
      const form = Form.submit($.model.form)
      const values = Form.validate(form).value
      return Option.isNone(values) ? $.evolve({ form }) : $.evolve({ form, submitting: true }).run(Authenticate.make(values.value))
    },
    Accepted: ($, { session }) => $.emit(LoginEvents.SignedIn({ session })),
    Rejected: $ => $.evolve({ form: form => Form.reject(form, { password: ["Invalid credentials"] }), submitting: false })
  },
  view: (h, model) => {
    const { fields: { email, password }, value } = Form.validate(model.form)
    const label = h.label.prop("textStyle", { font: "headline" })
    const error = h.label.prop("textStyle", { font: "caption", color: "red" })
    const submit = LoginMessage.Submit()
    return h.stack.prop("spacing", 8).prop("alignment", "leading").children(
      h.label.prop("textStyle", { font: "display" }).prop("value", "Sign In"),
      h.label.prop("textStyle", { color: "secondary", wrap: true }).prop("value", 'Use a demo email and the password "password". Nothing is sent over the network.'),
      label.prop("value", email._tag === "Valid" ? "Email ✓" : "Email"),
      h.textField.prop("controlStyle", "glass").prop("accessibilityLabel", "Email").prop("placeholder", "you@example.com").prop("value", email.value)
        .prop("disabled", model.submitting).prop("size", { width: 300 }).on("edit", ({ value }) => LoginMessage.Email({ value })).on("submit", submit),
      email._tag === "Invalid" && error.prop("value", email.errors[0]),
      label.prop("value", password._tag === "Valid" ? "Password ✓" : "Password"),
      h.secureField.prop("controlStyle", "glass").prop("accessibilityLabel", "Password").prop("placeholder", "Demo password").prop("value", Redacted.value(password.value))
        .prop("disabled", model.submitting).prop("size", { width: 300 }).on("edit", ({ value }) => LoginMessage.Password({ value: Redacted.make(value) })).on("submit", submit),
      password._tag === "Invalid" && error.prop("value", password.errors[0]),
      h.button.prop("controlStyle", "glassProminent").prop("title", model.submitting ? "Signing in..." : "Sign In")
        .prop("disabled", model.submitting || Option.isNone(value)).on("press", submit))
  }
})

const Message = UiSchema.TaggedEnum({ ChangedRoute: { route: Routes }, Open: { route: Routes }, SignedIn: { session: Session }, SignOut: {}, Back: {}, Forward: {} })
const sessionStore = KeyValueStore.KeyValueStore.useSync(kv => KeyValueStore.toSchemaStore(kv, Session))
const key = "auth_session"
class Persist extends Command.Service<Persist>()("auth/Persist", { args: { session: Schema.Option(Session) } }) {
  static readonly layer = this.toLayer(Effect.map(sessionStore, store => ({ session }) =>
    (Option.isSome(session) ? store.set(key, session.value) : store.remove(key)).pipe(
      Effect.catch(error => Console.error("Could not persist gallery session:", error.message)))))
}
const redirect = (route: typeof Routes.Type) => Router.replace(Routes, route).pipe(Command.asNoop)
const targets = [
  { id: "/", title: "Home  ·  /" }, { id: "/login", title: "Sign In  ·  /login" },
  { id: "/dashboard", title: "Dashboard  ·  /dashboard" }, { id: "/settings", title: "Settings  ·  /settings" },
  { id: "/missing", title: "Missing page  ·  /missing" }
]
const App = component({ name: "Auth", props: Schema.Struct({ route: Routes, session: Schema.Option(Session) }), model: Model, message: Message }).make({
  init: $ => {
    const model = guard($.props.route, $.props.session)
    return model.route._tag === $.props.route._tag ? model : $.set(model).run(redirect(model.route))
  },
  update: {
    ChangedRoute: ($, { route }) => {
      const model = guard(route, $.model._tag === "LoggedIn" ? Option.some($.model.session) : Option.none())
      return model.route._tag === route._tag ? model : $.set(model).run(redirect(model.route))
    },
    Open: ($, { route }) => $.run(Router.push(Routes, route).pipe(Command.asNoop)),
    SignedIn: ($, { session }) => $.set(Model.LoggedIn({ session, route: Private.Dashboard() }))
      .run(Persist.make({ session: Option.some(session) }), redirect(Private.Dashboard())),
    SignOut: $ => $.set(Model.LoggedOut({ route: Public.Home() })).run(Persist.make({ session: Option.none() }), redirect(Public.Home())),
    Back: $ => $.run(Router.Back.make().pipe(Command.asNoop)), Forward: $ => $.run(Router.Forward.make().pipe(Command.asNoop))
  },
  subscriptions: ({ model }) => [Router.subscription(Routes, model.route, route => Message.ChangedRoute({ route }))],
  view: (h, model) => {
    const title = h.label.prop("textStyle", { font: "display", wrap: true })
    const eyebrow = h.label.prop("textStyle", { font: "eyebrow", color: "accent" })
    const subtitle = h.label.prop("textStyle", { font: "headline" })
    const body = h.label.prop("textStyle", { color: "secondary", wrap: true })
    const column = h.stack.prop("alignment", "leading").prop("spacing", 12)
    const button = h.button.prop("controlStyle", "glass")
    const nav = (name: string, route: typeof Routes.Type, primary = false) => button.prop("controlStyle", primary ? "glassProminent" : "glass")
      .prop("title", name).on("press", Message.Open({ route }))
    const stat = (name: string, value: string) => h.stack.prop("spacing", 4).prop("size", { minWidth: 124 }).children(
      title.prop("value", value), body.prop("value", name))
    const notFound = (path: string) => column.children(title.prop("value", "404 - Page Not Found"), body.prop("value", `The path "/${path}" was not found.`),
      model._tag === "LoggedIn" ? nav("Go to Dashboard", Private.Dashboard()) : nav("Go Home", Public.Home()))
    const page = model._tag === "LoggedOut" ? Public.match(model.route, {
      Home: () => column.children(title.prop("value", "Welcome to Auth Example"),
        body.prop("value", "Sign in to open your dashboard and account settings. This example keeps a local demo session on this Mac."),
        nav("Sign In", Public.Login(), true), subtitle.prop("value", "Try a protected route"),
        body.prop("value", "Open Dashboard or Settings while signed out. Both routes take you to Sign In."),
        h.row.children(nav("Dashboard", Private.Dashboard()), nav("Settings", Private.Settings()))),
      Login: () => column.children(Login(h, { onEmit: { SignedIn: ({ session }) => Message.SignedIn({ session }) } }), nav("Back to Home", Public.Home())),
      NotFound: ({ params }) => notFound(params["*"])
    }) : Private.match(model.route, {
      Dashboard: () => column.children(title.prop("value", `Welcome back, ${model.session.name}!`), body.prop("value", "Here is your dashboard."),
        h.row.prop("spacing", 14).children(stat("Total Sessions", "42"), stat("Active Projects", "7"), stat("Tasks Completed", "128")), nav("Settings", Private.Settings(), true)),
      Settings: () => column.children(title.prop("value", "Settings"), subtitle.prop("value", "Account Information"),
        h.grid.prop("columns", 2).prop("spacing", 10).children(body.prop("value", "User ID"), h.label.prop("value", model.session.userId),
          body.prop("value", "Email"), h.label.prop("value", model.session.email), body.prop("value", "Name"), h.label.prop("value", model.session.name)),
        h.row.children(nav("Dashboard", Private.Dashboard(), true), button.prop("title", "Sign Out").on("press", Message.SignOut()))),
      NotFound: ({ params }) => notFound(params["*"])
    })
    return h.desktop.prop("title", model.route._tag === "Home" ? "Auth" : `${model.route._tag} | Auth`).children(
      h.stack.prop("alignment", "fill").prop("padding", 22).prop("spacing", 16).children(
        h.row.prop("spacing", 8).children(
          h.image.prop("source", { symbol: model._tag === "LoggedIn" ? "lock.open.fill" : "lock.fill", description: "Session state" }).prop("size", { width: 21, height: 21 }),
          eyebrow.prop("value", "AUTH  /  SESSION"), subtitle.prop("value", model._tag === "LoggedIn" ? `Signed in as ${model.session.email}` : "Signed out")),
        h.row.prop("spacing", 8).children(
          button.prop("title", "Back").on("press", Message.Back()), button.prop("title", "Forward").on("press", Message.Forward()),
          h.menuButton.prop("controlStyle", "glass").prop("title", "Open Route").prop("items", targets)
            .on("action", path => Message.Open({ route: Option.getOrThrow(Routes.parse(path)) })),
          h.label.prop("textStyle", { font: "monospaced", color: "secondary" }).prop("value", Routes.print(model.route))),
        h.scroll.prop("size", { minHeight: 300 }).children(h.stack.prop("alignment", "fill").prop("padding", 6).prop("spacing", 8).children(
          eyebrow.prop("value", model._tag === "LoggedIn" ? "PRIVATE WORKSPACE" : "PUBLIC WORKSPACE"), page))))
  }
})

const props = Effect.gen(function*() {
  const route = yield* Router.currentRoute(Routes)
  const session = yield* sessionStore.pipe(Effect.flatMap(store => store.get(key)), Effect.orElseSucceed(() => Option.none<typeof Session.Type>()))
  return { route, session }
})
start(App, props, { layer: Layer.mergeAll(routerLayer(Routes), Persist.layer.pipe(Layer.provideMerge(keyValueStoreLayer))) })
