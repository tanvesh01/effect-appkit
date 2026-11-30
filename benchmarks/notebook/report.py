import collections, csv, json, math, statistics, sys
from pathlib import Path

d=collections.defaultdict(list); rounds=collections.defaultdict(list); scroll=collections.defaultdict(list)
for r in csv.DictReader(open(sys.argv[1])):
    k=(r['metric'],r['side']); v=float(r['value']); d[k].append(v); rounds[k,r['pass']].append(v)
    if r['metric']=='scrollHz': scroll[r['side']].append(float(r['scrollDelta']))
if '--trace' in sys.argv:
    fields = ('create', 'remove', 'insert', 'set', 'props', 'bytes', 'bridgeMs', 'updateMs', 'viewMs', 'flushMs')
    results = collections.defaultdict(list)
    for ((metric, side), run), samples in rounds.items():
        action = {'filterOnMs': 'search', 'filterOffMs': 'clear', 'taskEditMs': 'SetLocalTaskDone'}.get(metric)
        if not action:
            continue
        log = Path(sys.argv[1]).parent / side / f'pass-{run}.log'
        traces = [json.loads(line.split('NOTEBOOK_TRACE ', 1)[1]) for line in log.read_text().splitlines() if 'NOTEBOOK_TRACE ' in line]
        writes = [r for r in traces if r['action'] == action and r['set'] > 0]
        warmup = 2 if metric == 'taskEditMs' else 1
        if len(writes) != len(samples) + warmup:
            sys.exit(f'{log}: {len(writes)} nonempty {action} flushes for {len(samples)} samples + {warmup} warmup')
        results[side, action].extend(writes[warmup:])
    for (side, action), rows in sorted(results.items()):
        print(f'{side} {action}: n={len(rows)} diagnostic medians',
              {k: round(statistics.median(r[k] for r in rows), 3) for k in fields})
    sys.exit()
for k,vs in sorted(d.items()):
    p95=sorted(vs)[math.ceil(len(vs)*.95)-1]
    print('%s %s: n=%d median=%.2f p95=%.2f passes=%s'%(*k,len(vs),statistics.median(vs),p95,[round(statistics.median(values),2) for (kk,_),values in rounds.items() if kk==k]))
print('scroll position deltas:', {side:[round(x,3) for x in vs] for side,vs in scroll.items()})
