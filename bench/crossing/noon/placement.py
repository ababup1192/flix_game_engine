"""Compare the same seven cuts. Run modes sequentially so they never share the GPU."""
import argparse
from pathlib import Path
import os
import re
import resource
import shutil
from statistics import mean, quantiles
import subprocess
import sys
import time

import record

OUT = record.ROOT / 'debug/placement'
FRAMES = (30, 145, 465, 565, 750, 874, 1185)


def configure(mode, diagnostics):
    os.environ['NOON_LAYOUT'] = {'A': 'manual', 'D': 'mixed', 'E': 'hybrid', 'F': 'hybrid'}.get(mode, 'instances')
    os.environ['FLIX_GE_NO_AUTO_STATIC'] = '1' if mode in ('B', 'E') else '0'
    for name in ('NOON_DIAG', 'FLIX_GE_FRAME_STATS', 'FLIX_GE_GPU_TIMER'):
        if diagnostics:
            os.environ[name] = '1'
        else:
            os.environ.pop(name, None)


def run(mode, task):
    configure(mode, task == 'diag')
    folder = OUT / mode
    folder.mkdir(parents=True, exist_ok=True)
    if task == 'frames':
        record.capture([n for f in FRAMES for n in range(f - 15, f + 1)])
        for j, frame in enumerate(FRAMES, 1):
            shutil.copyfile(record.OUT / f'frame-{16*j}.png', folder / f'{frame}.png')
        return
    record.measure()
    path = folder / f'{task}.log'
    shutil.copyfile(record.OUT / 'run.log', path)
    rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    if sys.platform != 'darwin':
        rss *= 1024
    (folder / f'{task}.rss').write_text(str(rss))


def summary(mode):
    folder = OUT / mode
    data = (folder / 'measure.log').read_text()
    stamps = [int(t) for t in re.findall(r'^frame \d+ (\d+)', data, re.M)]
    frames = record.CUTS[-1]
    times = stamps[-frames-1:]
    ms = [(b-a)*1e-6 for a, b in zip(times, times[1:])]
    diag = (folder / 'diag.log').read_text()
    samples = [tuple(map(int, row.split()[1:])) for row in diag.splitlines() if row.startswith('diag ')]
    rows = [r for r in samples if r[0] >= len(stamps) - frames - 1]
    if len(ms) != frames or len(rows) != frames:
        raise ValueError(f'{mode}: incomplete trace')
    gpu = re.findall(r'GPU ([0-9.]+)ms', diag)
    gpu_ms = gpu[-1] if len(gpu) >= 2 else 'n/a'
    mib = int((folder / 'measure.rss').read_text()) / 2**20
    print(f'{mode}  {1000/mean(ms):6.1f}  {quantiles(ms,n=100,method="inclusive")[94]:6.2f}'
          f'  {max(ms):6.2f}  {mean(r[4] for r in rows)/1e6:6.2f}  {gpu_ms:>6}'
          f'  {mean(r[1] for r in rows):7.1f}  {mib:6.1f}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('task', choices=['measure', 'diag', 'frames', 'summary', 'compare'])
    parser.add_argument('modes', nargs='*', default=['A','B','C'])
    args = parser.parse_args()
    if args.task == 'summary':
        print('   ticks/s  p95 ms  max ms  CPU ms  GPU ms    draws  MiB')
    for mode in args.modes:
        if mode not in ('A','B','C','D','E','F'):
            parser.error('expected A, B, C, D, E or F')
        if args.task == 'summary':
            summary(mode)
        elif args.task == 'compare':
            for f in FRAMES:
                if (OUT / mode / f'{f}.png').read_bytes() != (OUT / 'A' / f'{f}.png').read_bytes():
                    raise ValueError(f'{mode}: frame {f} differs from A')
            print(f'{mode} matches A on {len(FRAMES)} frames')
        elif len(args.modes) == 1:
            run(mode, args.task)
        else:
            # Keep peak RSS per invocation and avoid carrying over environment overrides.
            print(mode, args.task, flush=True)
            subprocess.run([sys.executable, str(Path(__file__).resolve()), args.task, mode], check=True)
            time.sleep(2)


if __name__ == '__main__':
    main()
