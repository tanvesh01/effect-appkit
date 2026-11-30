"""Regenerate the two SVG figures from the checked-in measurement samples."""

import csv
from collections import defaultdict
from math import floor, log10
from pathlib import Path
from statistics import median
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent
RENDERERS = (("appkit", "AppKit", "#195b91"), ("swiftui", "SwiftUI", "#a7430b"))
WIDTH = 860


class Figure:
    def __init__(self, title, description, height):
        self.svg = [
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{height}" '
            f'viewBox="0 0 {WIDTH} {height}" role="img" aria-labelledby="title desc">',
            f'<title id="title">{escape(title)}</title><desc id="desc">{escape(description)}</desc>',
            '<style>text{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;'
            'font-variant-numeric:tabular-nums;fill:#172c3d}.muted{fill:#425869}</style>',
            f'<rect width="{WIDTH}" height="{height}" fill="white"/>',
        ]
        self.text(24, 39, title, 29, bold=True)

    def text(self, x, y, label, size=16, *, bold=False, muted=False, anchor="start"):
        self.svg.append(f'<text x="{x:g}" y="{y:g}" font-size="{size}" '
                        f'font-weight="{650 if bold else 400}" class="{"muted" if muted else ""}" '
                        f'text-anchor="{anchor}">{escape(label)}</text>')

    def axis(self, x, width, y, bottom, peak):
        magnitude = 10 ** floor(log10(peak))
        limit = next(n * magnitude for n in (1, 2, 2.5, 3, 4, 5, 6, 8, 10) if n * magnitude >= peak)
        for fraction in (0, .5, 1):
            pos = x + fraction * width
            self.text(pos, y, f"{limit * fraction:g}", 14, anchor="middle", muted=True)
            self.svg.append(f'<path d="M{pos:g} {y + 6}V{bottom}" stroke="{("#879aa6" if not fraction else "#d6e0e6")}"/>')
        return width / limit

    def bar(self, x, y, scale, value, color, digits):
        width = scale * value
        self.svg.append(f'<rect x="{x}" y="{y - 9}" width="{width:.4f}" height="11" fill="{color}"/>')
        self.text(x + width + 7, y + 1, f"{value:.{digits}f}", 15, bold=True)

    def save(self, name):
        directory = ROOT / "figures"
        directory.mkdir(exist_ok=True)
        (directory / name).write_text("\n".join([*self.svg, "</svg>", ""]), encoding="utf-8")


def notebook():
    samples = defaultdict(list)
    with (ROOT / "results/notebook-window.csv").open(newline="") as file:
        for row in csv.DictReader(file):
            samples[row["metric"], row["side"]].append(float(row["value"]))
    values = {key: median(group) for key, group in samples.items()}
    f = Figure("Travel Notebook: visible interaction latency",
               "Medians from the captured Naples queue. Search entry is quicker with SwiftUI; clearing search and editing a task are quicker with AppKit. Scroll cadence is nearly identical.", 600)
    f.text(24, 66, "Median time from input to the first changed frame in the captured queue region.", muted=True)
    latency = [("scrollFirstMs", "Start scrolling"), ("filterOnMs", "Search: type B"),
               ("filterOffMs", "Search: delete B"), ("taskEditMs", "Toggle a task")]
    for y, heading, rows, digits in [
        (102, "First visible change (ms)  ·  Lower is better", latency, 1),
        (414, "Scroll cadence (changed frames/s)", [("scrollHz", "Scroll the queue")], 2),
    ]:
        f.text(24, y, heading, 20, bold=True)
        peak = max(values[metric, side] for metric, _ in rows for side, _, _ in RENDERERS)
        scale = f.axis(286, 474, y + 24, y + 30 + 57 * len(rows), peak)
        for i, (metric, label) in enumerate(rows):
            start = y + 52 + i * 57
            f.text(24, start + 9, label, 17, bold=True)
            for j, (side, name, color) in enumerate(RENDERERS):
                line = start + j * 21
                f.text(201, line, name, 15)
                f.bar(286, line, scale, values[metric, side], color, digits)
    def pair(metric):
        return " / ".join(f"{values[metric, side]:.2f}" for side, _, _ in RENDERERS)

    f.text(24, 534, f"AppKit / SwiftUI medians: input {pair('scrollInputHz')} Hz; gap between changed frames {pair('scrollGapMs')} ms.", muted=True)
    counts = {tuple(len(samples[metric, side]) for metric in ("scrollHz", "filterOnMs", "filterOffMs", "taskEditMs")) for side, _, _ in RENDERERS}
    (scrolls, entries, clears, edits), = counts
    f.text(24, 561, f"Per renderer: {scrolls} scrolls, {entries} search entries, {clears} clears and {edits} task edits.", muted=True)
    f.text(24, 584, "Changed frames are not display refreshes; the capture does not measure end-to-end completion.", 15, muted=True)
    f.save("notebook-window.svg")


def renderer():
    samples = defaultdict(list)
    for rows in (32, 128):
        with (ROOT / f"results/renderer-{rows}.csv").open(newline="") as file:
            for side, _, work, container, count, _, patch_ns, total_ns, _ in csv.reader(file):
                assert int(count) == rows
                samples[work, rows, container, side].append((int(patch_ns), int(total_ns)))
    values = {key: tuple(median(ns) / 1e6 for ns in zip(*group)) for key, group in samples.items()}
    f = Figure("Keyed checkbox lists: update cost",
               "Offscreen medians through patch and through display flush. SwiftUI has lower reversal costs for both list sizes and container types. Toggle costs through flush are mixed.", 752)
    f.text(24, 66, "Two checkpoints from the same event; through flush includes the patch. Medians in ms, lower is better.", muted=True)
    for y, work, label in [(104, "reverse", "Reverse every key"), (418, "toggle", "Toggle one checkbox")]:
        f.text(24, y, label, 21, bold=True)
        scales = []
        for col, (x, heading) in enumerate([(260, "Through patch (ms)"), (570, "Through flush (ms)")]):
            f.text(x, y + 28, heading, 16, bold=True)
            peak = max(v[col] for key, v in values.items() if key[0] == work)
            scales.append(f.axis(x, 208, y + 52, y + 267, peak))
        f.text(24, y + 52, "Rows / container", 14, muted=True)
        for i, (rows, container) in enumerate([(32, "builtin"), (32, "custom"), (128, "builtin"), (128, "custom")]):
            start = y + 78 + i * 51
            f.text(24, start + 9, f"{rows} · {'built-in' if container == 'builtin' else 'custom'}", 17, bold=True)
            for j, (side, name, color) in enumerate(RENDERERS):
                line = start + j * 20
                f.text(169, line, name, 15)
                for x, scale, value in zip((260, 570), scales, values[work, rows, container, side]):
                    f.bar(x, line, scale, value, color, 3)
    counts = {rows: {len(v) for key, v in samples.items() if key[1] == rows} for rows in (32, 128)}
    (n32,), (n128,) = counts[32], counts[128]
    f.text(24, 715, f"Per renderer and case: {n32} samples at 32 rows; {n128} at 128. Each panel starts at zero on its own scale.", 15, muted=True)
    f.text(24, 738, "Through flush includes forced layout, display and a Core Animation flush; it is not time to an onscreen frame.", 15, muted=True)
    f.save("renderer-microbench.svg")


if __name__ == "__main__":
    notebook()
    renderer()
