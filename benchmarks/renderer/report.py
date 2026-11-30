import collections, csv, math, statistics, sys

rows = collections.defaultdict(list)
with open(sys.argv[1]) as samples:
    for side, run, op, mode, n, i, patch, total, ops in csv.reader(samples):
        rows[op, mode, side].append((int(patch) / 1e6, int(total) / 1e6, int(ops)))
for key, values in rows.items():
    patch, total, ops = zip(*values)
    print(*key, 'samples', len(total), 'patch_p50_ms', round(statistics.median(patch), 3),
          'layout_display_p50_ms', round(statistics.median(total), 3),
          'total_p95_ms', round(sorted(total)[math.ceil(len(total) * .95) - 1], 3), 'writes', set(ops))
