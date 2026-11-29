import * as Schema from "effect/Schema"

export const Connector = Schema.Struct({
  name: Schema.String, url: Schema.String, tools: Schema.Array(Schema.String), tokenEnv: Schema.String
})
export type Connector = { name: string; url: string; tools: string[]; tokenEnv: string }
export type Evidence = { source: string; text: string; url: string }
export type Brief = { id: string; title: string; summary: string; updatedAt: string; layout: "list" | "timeline"; evidence: Evidence[] }

export const Request = Schema.Union([
  Schema.Struct({ op: Schema.Literal("state") }),
  Schema.Struct({ op: Schema.Literal("discover"), ...Connector.fields }),
  Schema.Struct({ op: Schema.Literal("ask"), question: Schema.String, requestId: Schema.String }),
  Schema.Struct({ op: Schema.Literal("connect"), ...Connector.fields }),
  Schema.Struct({ op: Schema.Literal("disconnect"), name: Schema.String })
])
