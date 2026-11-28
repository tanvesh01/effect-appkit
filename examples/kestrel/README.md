# Travel Notebook Example

A native travel notebook with a shared checklist. [`notebook.ts`](notebook.ts) owns the data and updates. [`desktop.ts`](desktop.ts) composes the split panes, library, reader and checklist in TypeScript using built-in views (`bun run demo:desktop`, no registrations). [`workspace.ts`](workspace.ts) and [`Native/`](Native/) remain the custom SwiftUI rendering shown in the recording.

Run these commands from the **repository root** on macOS with Bun and Xcode:

```sh
bun install --frozen-lockfile --ignore-scripts
bun run demo:workspace
```

To drive a fresh debug window instead, start `bun run devtools --dispatch`, then `EFFECT_APPKIT_DEVTOOLS=dispatch bun run demo:workspace` in another terminal. Run `node examples/kestrel/check-workspace.mjs` in a third terminal: it discovers the live root through MCP, toggles the Courmayeur booking, verifies the result, and restores it. The [walkthrough](../../docs/docs/examples/kestrel-workspace.mdx) also shows how to do this with your own agent.

## Recording and GIF

The [original MP4](../../docs/public/images/kestrel-workspace.mp4) and [animated GIF](../../docs/public/images/kestrel-workspace.gif) live in the docs asset directory so the repository holds only one copy of the shipped recording. Regenerate the GIF using Cap Desktop on macOS:

```sh
sh examples/kestrel/export-gif.sh
```

The script wraps the supplied MP4 as a temporary Cap project, validates it, and uses Cap’s GIF exporter at 12 fps. It preserves the edits already in the recording. Pass an output path to write a separate copy, or set `CAP_CLI` if Cap is installed elsewhere. No upload or new recording is needed.
