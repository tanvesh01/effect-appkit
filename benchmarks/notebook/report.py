import collections, csv, math, statistics, sys

d=collections.defaultdict(list); rounds=collections.defaultdict(list); scroll=collections.defaultdict(list)
for r in csv.DictReader(open(sys.argv[1])):
    k=(r['metric'],r['side']); v=float(r['value']); d[k].append(v); rounds[k,r['pass']].append(v)
    if r['metric']=='scrollHz': scroll[r['side']].append(float(r['scrollDelta']))
for k,vs in sorted(d.items()):
    p95=sorted(vs)[math.ceil(len(vs)*.95)-1]
    print('%s %s: n=%d median=%.2f p95=%.2f passes=%s'%(*k,len(vs),statistics.median(vs),p95,[round(statistics.median(values),2) for (kk,_),values in rounds.items() if kk==k]))
print('scroll position deltas:', {side:[round(x,3) for x in vs] for side,vs in scroll.items()})
