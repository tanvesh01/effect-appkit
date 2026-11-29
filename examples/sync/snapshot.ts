import * as Schema from "effect/Schema"

const Title = Schema.String.check(Schema.isPattern(/\S/))
export const TripTask = Schema.Struct({
  id: Schema.String.check(Schema.isPattern(/^[a-zA-Z0-9_-]{1,100}$/)),
  title: Title,
  done: Schema.Boolean
})

export const TripSnapshot = Schema.Struct({
  revision: Schema.Int.check(Schema.isGreaterThanOrEqualTo(0)),
  title: Title,
  tasks: Schema.Array(TripTask)
})
