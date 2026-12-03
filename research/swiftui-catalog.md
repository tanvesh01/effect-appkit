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

## Group and presentation values

After `bun run catalog:refresh`, run `node scripts/presentation-controls.mjs --refresh` to extract the SDK names into `schema/presentation-controls.json`. Offline builds use that file for the builder types, wire checks, and generated Swift values. `bun run generate:style` regenerates `PresentationControls.swift`; `bun run generate:reference` updates the public reference. Review platform availability before accepting new names.

The snapshot covers FormStyle, the two stock PresentationDetents, named popover geometry, and Visibility. `bounds` maps to a rectangle; the other attachment names map to unit points. An SF Symbol name on a tab is string metadata, not a fixed enum. See the [guide](../docs/docs/guides/swiftui-controls.mdx) for defaults and the limits of each builder.
## Controls and inputs

After `bun run catalog:refresh`, run `node scripts/input-controls.mjs --refresh` to extract named stock values into `schema/input-controls.json`. Normal builds use the snapshot offline: `bun run generate:style` updates native decoding and modifiers; `bun run generate:reference` lists the public builder props. The pinned inventory includes `TextFieldStyle.bordered`, which the Xcode 16.4 and 26.3 SDKs do not declare for either target. Do not expose it until the native builds support it. Watch-only gauge values are not included.

These bindings do not implement custom Swift style bodies. Checkbox still needs a child-label slot. Slider editing start/end and stepper increment/decrement actions or editing callbacks need event contracts. Progress needs a current-value view slot. Gauge labels remain text; see the marked-value decision above. Formatted text fields need parsing and commit rules. Secure fields share single-line modifiers, not a new secure logging scheme. The multiline editor wraps platform text views: selection requires index conversion and cursor preservation, not a generated SwiftUI style.
## Layout values

Run `bun run catalog:refresh` and then `node scripts/layout-controls.mjs --refresh` to refresh the grid, grid-row, spacer and scroll snapshot. The script checks each constructor or modifier against the pinned SDK inventories and selects named `Alignment`, `VerticalAlignment` and `ScrollIndicatorVisibility` members present on both platforms. The snapshot feeds the TypeScript builders, wire checks and history. `bun run generate:style` emits the native decoder offline; `bun run generate:reference` updates the prop tables. Cell spans use the shared style schema. Row identity and selection events need a native list implementation; they are not generated from SDK names.

## Button inventory

`node scripts/node-controls.mjs --refresh` reads the pinned SDK symbol inventories from `dist/swiftui-catalog/` and updates `schema/button-controls.json` and `schema/symbol-label-controls.json`. The TypeScript builder, wire validation and visual history consume those files. `node scripts/label-modifiers.mjs --refresh` refreshes the named scalar text values in `schema/style.schema.json`. Stroke cap and join are Core Graphics enums, not SwiftUI catalog members; the schema lists their supported cases. `bun run generate:style` regenerates native decoding and modifier application offline; `bun run generate:reference` updates the public prop table. Review availability on SDK upgrades: platform membership alone does not identify the minimum OS or a safe fallback.

This generates the named constant values, not overloads that take arguments (such as `roundedRectangle(radius:)`), localized resources, App Intents, arbitrary Swift style bodies or inherited View modifiers. A child label and an Effect `press` message use the renderer’s composition and event support instead.

`button` answers two separate questions: which SwiftUI declarations are in the supplied inventory, and which Apple **pages** have a renderer source/test citation? It does not infer one from the other.

```sh
d=dist/swiftui-catalog
button() { node scripts/swiftui-catalog.mjs button "$d/apple.json" "$d/coverage.json" "$d/coverage_overlays.json" schema/swiftui-evidence.json "$d/working-pages" "$@"; }
button --expect research/button-inventory-pin.json > "$d/button-inventory.json"
jq '.counts' "$d/button-inventory.json"
jq '.groups.button.pages[] | {path, docc, pathEvidence}' "$d/button-inventory.json"
jq '.groups.inheritedView.pages[] | select(.uncertain != []) | {path, uncertain}' "$d/button-inventory.json"
```

The [offline pin](button-inventory-pin.json) records the 2026-12-02 input and DocC cache hashes, counts and digest of the entire scoped inventory. The large inputs are not in Git. For a new inventory, refresh the inputs as above and use an existing or empty DocC directory; omit `--expect` for that first run. Missing pages remain uncertain. Review the differences before saving a new pin with `jq '{schema,counts,provenance,inventorySha256}' "$d/button-inventory.json" > research/button-inventory-pin.json`. A newly downloaded Apple index or cache need not reproduce the dated pin. `bun test Tests/swiftui-catalog.test.ts` uses local fixtures and needs neither downloads nor Xcode.

The pin contains **17 Button pages identifying 37 distinct SDK declarations**, including the Button type itself. Two other Button SDK entries (`Body`, `body`) have no matching navigation page. The 5 role pages, 64 style/configuration pages, and 21 control-option pages (ControlSize, ButtonBorderShape, ButtonSizing, ButtonRepeatBehavior) have no confirmed DocC identities in this cache. That is a documentation gap, not a statement that the APIs are unavailable. The style scope uses SwiftUI type names ending in `ButtonStyle` (except `MenuButtonStyle` families) and the two style configuration types. Menu styles, toggle styles, third-party conformers and other modules are not a claim about Button.

`inheritedView` keeps **all 1,032 indexed View member pages**, not just the methods already bound or known to apply to Button. These include non-modifiers, overloaded methods, constrained extensions and APIs for other platforms. Of these pages, 869 have at least one unresolved identity question. `sdkWithoutCandidatePage` also retains SwiftUI SDK members absent from name matches in the scoped index. Counts of distinct identified declarations, uncertain pages and cited pages are different measures and must not be added or reported as a completion percentage.

`pathEvidence` is copied verbatim from the evidence ledger. Read its binding and test scope: a View citation may describe another node kind; a citation on a group page proves nothing about individual overloads. SDK platform lists, resolved identities, and tests cited but not run are not runtime availability checks. For example, the glass prop has wire evidence and a native fallback; it does not imply native glass on macOS 14 or iOS 17. Unassessed means there is no ledger entry, not that the binding is absent.
