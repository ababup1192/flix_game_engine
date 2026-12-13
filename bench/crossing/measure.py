"""Measure application update intervals, independent of the capture passes."""
from pathlib import Path
import re
from statistics import quantiles

for player in ('fge', 'godot', 'unity'):
    log = Path('debug', player+'-run.log').read_text()
    resolution = 'Framebuffer size: 1920x1080' if player=='fge' else 'render (1920, 1080)' if player=='godot' else 'render 1920 x 1080'
    if resolution not in log:
        raise ValueError(f'{player}: expected 1920x1080')
    ticks = [(int(i), int(t)) for i, t in re.findall(r'^frame (\d+) (\d+)', log, re.M)]
    if [i for i, t in ticks] != list(range(1800)):
        raise ValueError(f'{player}: expected frames 0..1799, got {len(ticks)}')
    ms = [(b-a)*1e-6 for (_, a), (_, b) in zip(ticks, ticks[1:])]
    if min(ms) <= 0:
        raise ValueError(f'{player}: non-monotonic time')
    print(player)
    for title, first, end in [('all',120,1799),('crowd',360,480),('east-west',1020,1140),('north-south',1440,1560)]:
        intervals = ms[first:end]
        p95 = quantiles(intervals, n=100, method='inclusive')[94]
        print(f'{title:12} {1000*len(intervals)/sum(intervals):5.1f} fps   p95 {p95:.2f} ms   max {max(intervals):.2f} ms')
