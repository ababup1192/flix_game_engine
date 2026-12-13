"""Report update intervals from a single uncaptured run (after 60 warm-up ticks)."""
from pathlib import Path
import re, statistics

for engine in ['fge','godot','unity']:
    log=(Path(__file__).parent/'debug'/f'{engine}-run.log').read_text()
    samples=[(int(i),int(t)) for i,t in re.findall(r'^frame (\d+) (\d+)',log,re.M)]
    if len(samples)!=240 or [i for i,_ in samples]!=list(range(240)):
        raise ValueError(f'{engine} incomplete run ({len(samples)} ticks)')
    times=[t for _,t in samples[60:]]
    dt=sorted((b-a)/1e6 for a,b in zip(times,times[1:]))
    if dt[0]<=0: raise ValueError(f'{engine} non-monotonic clock')
    print(f'{engine:8} {1000/statistics.mean(dt):5.1f} updates/s  median {statistics.median(dt):5.2f} ms  p95 {dt[int(.95*len(dt))]:5.2f} ms')
