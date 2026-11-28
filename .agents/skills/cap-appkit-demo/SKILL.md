---
name: cap-appkit-demo
description: Record a short, cursor-free Cap Studio demo of a native Effect AppKit window, drive it through Effect UI DevTools, export the MP4, and leave the editable project open in Cap.
---

# Record a native app with Cap

Use this when asked to film a running app or make an agent-driven product demo. Cap records; the app's DevTools controls the model. Do not move the pointer, simulate clicks or typing, or use screen capture from another recorder as a fallback.

## Prepare the shot

- Use the installed `CAP=/Applications/Cap.app/Contents/MacOS/cap-cli`; no global shim, login, or upload required. Check `"$CAP" doctor --json` for capture permission and `"$CAP" record status --json` before starting. Do not stop someone else's recording or change privacy permissions.
- Prefer the requested running app if it has a controllable DevTools session. Otherwise preserve it and launch an isolated debug instance from the same bundle. See the repository README and `Tests/devtools-counter.mjs` for the pinned server and working MCP client. Start the server with `--dispatch` **before** launching the debug app with `EFFECT_APPKIT_DEVTOOLS=dispatch`; set `EFFECT_APPKIT_DEVTOOLS_PORT` to match an unused local server port. Discover the session, root instance and message schema; never assume session or instance IDs.
- Use a slightly narrower window (travel notebook: **1280×810** rather than 1440×810). Size the actual window before capture; cropping a wider window changes the composition. If the host enforces its launch geometry, change only a disposable demo launcher, not the shipped app. Verify Cap's reported bounds. Hide Cap's floating panel and other overlapping windows before starting; a selected-window export can still contain the floating panel. Restore anything you hid.
- Use `"$CAP" record windows --json` to match the exact window by ID, title, bundle identity and bounds. With duplicate titles, cross-check the window owner PID against the instance you launched. Never fall back to recording the display. Leave mic, camera and system audio off.

## Record one short sequence

Stay on one document. For the travel notebook, start in **dark mode**, cycle the task filters, check several tasks in a quick sequence, then add and complete a named task. Read the model after each dispatch. For a theme demo, switch once to light on the **same document**. The notebook’s appearance is native, not an Effect message: invoke its existing **View → Appearance → Dark/Light** menu action by name (`AXPress`, without moving the pointer) and verify the selected menu item's checkmark. Never change macOS-wide appearance. If asked for strictly DevTools-only actions, do not silently substitute native UI input for a missing message.

Use a fresh `.cap` path. For a strict ten-second limit, record **9 seconds**, not ten. With a different limit, leave similar headroom. Start Cap in the foreground as a child process:

```sh
"$CAP" record start --window "$WINDOW_ID" --mode studio --fps 60 \
  --duration 9 --path "$PROJECT" --json
```

Read stdout as newline-delimited JSON while Cap runs. Wait for `type: started` **before** the first action. For a brisk agent-driven take, send and verify individual checkbox changes about 0.2–0.35 seconds apart; give filters and new content a little longer. For the travel notebook these are `{_tag:"Interact", action, value}`; `filter`, `toggle`, and `add` take the filter label, task ID, and task title respectively. Discover the new task ID from `get_state`. Stop sending before the deadline so the final result holds. Require successful exit and `type: stopped` with `recordingMetaExists: true`.

Use Cap’s editable **Zoom → Manual** segments, not a baked-in crop or cursor-follow animation. Note action times relative to `started`. Before export, merge two objects into `.timeline.zoomSegments` for the new take: one centered on the filter strip, the other on the active checklist. Example shape: `{"start":0.2,"end":1.8,"amount":1.35,"mode":{"manual":{"x":0.36,"y":0.04}}}`. Coordinates are normalized to the captured window. Place anchors from a real frame, lead the action slightly, and return to the full window at the end. Inspect frames from both zooms after export.

## Export, verify, and hand off

Hide the cursor in Cap as well; suppressing recorded cursor rendering is **not** a substitute for avoiding pointer actions. Preserve the rest of the project's configuration:

```sh
"$CAP" project config set "$PROJECT" --settings-json \
  "$(jq -c '.cursor.hide = true' "$PROJECT/project-config.json")" --json
"$CAP" project validate "$PROJECT" --json
"$CAP" export "$PROJECT" --output "$VIDEO" --fps 60 --resolution 1280x810 --quality maximum --json
ffprobe -v error -show_entries format=duration:stream=codec_name,width,height -of compact "$VIDEO"
ffmpeg -nostdin -v error -xerror -i "$VIDEO" -f null -
```

1. Require a valid project, completed export, duration **strictly below** the requested limit and clean decode. Inspect actual frames from the beginning, middle and end: target window only, no cursor or recorder panel, legible controls, requested visual changes. Verify both palettes when recording a theme switch.
2. Keep the MP4 in a fresh `Examples/` path and the **whole** editable `.cap` package under `~/Movies/`. Never overwrite an earlier take. Close only the disposable app/server you started.
3. Run `open -a /Applications/Cap.app "$PROJECT"` **on the final package path**, not the MP4. Verify Cap is frontmost with a **Cap Editor** window before saying the editor is open. Link the MP4 and give the editable project path. Do not upload or push unless asked.
