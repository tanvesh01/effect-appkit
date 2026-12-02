# SwiftUI API inventory

`bun run catalog:refresh` downloads Apple's [SwiftUI navigation index](https://developer.apple.com/tutorials/data/index/swiftui) and the SDK symbol inventories from [ComposeSwiftUI](https://github.com/NucleusFramework/ComposeSwiftUI/tree/f0c2a3613bdf62cbb99cddf8e107f7a137a5a1b7/generator). It writes the inputs, upstream license and `catalog.json` to `dist/swiftui-catalog/`. It does not require Xcode. The SDK data is pinned; Apple serves a live index. Keep the input files with a dated audit to replay it offline:

```sh
dir=dist/swiftui-catalog
node scripts/swiftui-catalog.mjs "$dir/apple.json" "$dir/coverage.json" "$dir/coverage_overlays.json" schema/swiftui-evidence.json > "$dir/replay.json"
```

Each distinct Apple path has one row. `sections` records every top-level topic where it occurs. `candidates` lists SDK symbol identifiers and platforms from the pinned data. Several candidates can share the same normalized name, especially for overloads. A single candidate is not a verified match. External pages, non-symbols and pages with no candidate remain in the inventory. SDK platforms are not a claim that Effect supports them.

For an exact declaration, fetch individual DocC pages into a local cache, then supply that directory as the fifth input. The catalog itself never fetches pages. `--limit` bounds network requests, and `--members` follows declarations listed on overload-group pages. For example:

```sh
dir=dist/swiftui-catalog
node scripts/swiftui-catalog.mjs fetch-docc "$dir/pages" --limit 12 --members '/documentation/swiftui/view/accessibilityhint(_:)'
node scripts/swiftui-catalog.mjs "$dir/apple.json" "$dir/coverage.json" "$dir/coverage_overlays.json" schema/swiftui-evidence.json "$dir/pages" > "$dir/resolved.json"
```

An `exact` match means Apple's symbol identifier matches an SDK candidate. A group can have unfetched members. Inspect `docc.declarations` for their identities; keep every original name candidate. Neither kind of match establishes renderer coverage.

To replay the overload audit offline, keep the three JSON inputs and the exact DocC cache together. The audit records their hashes, including which pages were absent. `--expect` rejects a changed input or cache. `--family` exports declarations for an Apple path prefix and lists uncertain candidates separately:

```sh
dir=dist/swiftui-catalog
audit() { node scripts/swiftui-catalog.mjs audit "$dir/apple.json" "$dir/coverage.json" "$dir/coverage_overlays.json" "$dir/pages" "$@"; }
audit > "$dir/audit.json"
audit --expect "$dir/audit.json" --family '/documentation/swiftui/view/frame' > "$dir/frame-family.json"
```

Use `queue` with the current checkout's evidence to find candidate implementation batches. It groups View modifiers by name and other declarations by top-level type. It lists guides and external pages separately:

```sh
node scripts/swiftui-catalog.mjs queue "$dir/apple.json" "$dir/coverage.json" "$dir/coverage_overlays.json" schema/swiftui-evidence.json "$dir/pages" --batches 8 > "$dir/work-queue.json"
```

The default queue favors cached declarations available on both macOS 14 and iOS 17. Its order is not a measure of developer value. An uncached page needs a lookup, not necessarily a new binding. Inspect partially covered families separately: path-level evidence for an overload group does not prove every member works.

`effect` comes only from `schema/swiftui-evidence.json`. Its initial 17 entries describe built-ins at `2373cf9`; later entries track bindings in this checkout, not a published release. `partial` identifies a restricted binding, `bound` applies to the documented API on the stated scope, and `unassessed` is an open question, not a missing implementation. Source and test paths let reviewers check a claim. A test citation is not a record of a native test run.

`notExposed` records a reviewed decision not to bind one declaration. It has `usr` (the precise identifier), `reason` (Apple's stated reason) and `source` (Apple's page for the same path). It has no `binding` or `test`, so it is not coverage. When the page is cached, the catalog rejects the entry unless that page documents this `usr` alone; an overload-group page cannot hold one. The row stays in the catalog with its reason. The queue counts it as `notExposed`, separate from `bound`, `followUp` and `needsReview`, lists it in its batch, and does not select a batch for it.

For each implementation batch, select a family and a specific declaration. Resolve overloads against Apple's declaration before designing the Effect API. Keep related event handling and native state in the same batch. Update evidence only for the paths the change implements. Keep compiled code, native behavior tested on-device, and deferred platform support distinct in review.

**Gauge marked-value labels are intentionally not exposed.** In both the [current-value overload](https://developer.apple.com/documentation/swiftui/gauge/init(value:in:label:currentvaluelabel:markedvaluelabels:)) and the [endpoint overload](https://developer.apple.com/documentation/swiftui/gauge/init(value:in:label:currentvaluelabel:minimumvaluelabel:maximumvaluelabel:markedvaluelabels:)), Apple says of `markedValueLabels`: “The method ignores this parameter.” The documented `GaugeStyleConfiguration` has no property for reading these labels. Both paths have `notExposed` evidence: they remain in the inventory and the queue, are not bound, and are not implementation work. This decision is based on the documented API, not a runtime observation.
