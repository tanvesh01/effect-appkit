import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeView, start } from "effect-appkit"
import * as Schema from "effect/Schema"

const query = { city: Schema.String, fahrenheit: Schema.Boolean }
const Model = Schema.Struct({ ...query, request: Schema.Number })
type ForecastQuery = typeof Model.Type
const Search = defineNativeView<{ initialCity: string }, Omit<ForecastQuery, "request">>("WeatherSearch")
const Report = defineNativeView<ForecastQuery>("WeatherReport")
const Message = UiSchema.TaggedEnum({ Search: query })
const initialCity = "London"

const WeatherDesk = component({ name: "WeatherDesk", model: Model, message: Message }).make({
  init: () => ({ city: initialCity, fahrenheit: false, request: 0 }),
  update: {
    Search: ({ model }, { city, fahrenheit }) => {
      const name = city.trim()
      // Repeating a valid search is also how the user retries a failed request.
      return name ? { city: name, fahrenheit, request: model.request + 1 } : model
    }
  },
  view: (h, model) => h.stack.children(
    Search({ initialCity }, values => Message.Search(values)),
    Report(model)
  )
})

start(WeatherDesk, {})
