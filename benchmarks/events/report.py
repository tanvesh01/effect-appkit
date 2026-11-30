import collections, csv, math, statistics, sys

samples = collections.defaultdict(list)
with open(sys.argv[1], newline="") as f:
    for row in csv.DictReader(f):
        key = row["shape"], row["endpoint"], row["variant"]
        samples[key].append(int(row["elapsed_ns"]) / int(row["events"]) / 1000)

print(f'{"shape":<9} {"endpoint":<11} {"variant":<9} {"samples":>7} {"p50 µs/event":>13} {"p95 µs/event":>13}')
for (shape, endpoint, variant), values in sorted(samples.items()):
    values.sort()
    p95 = values[math.ceil(0.95 * len(values)) - 1]
    print(f'{shape:<9} {endpoint:<11} {variant:<9} {len(values):7} {statistics.median(values):13.3f} {p95:13.3f}')
