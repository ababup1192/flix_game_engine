"""Run in a scratch copy of engine with Visible.flix in src and FLIX set to bin/flix."""
import os, statistics, subprocess, sys, time
proc = subprocess.Popen([os.environ['FLIX'], 'run', '--entrypoint', sys.argv[1] if len(sys.argv) > 1 else 'Visible.measure'],
                        stdout=subprocess.PIPE, text=True)
for line in proc.stdout:
    if not line.startswith('batch '):
        print(line.strip())
        continue
    now = time.monotonic_ns()
    _, n, mode, b, checksum = line.split()
    if b == '0':
        times = []
    if int(b) >= 5:
        times.append((now-last) / (1000000//int(n)) / 1000)
    last = now
    if b == '11':
        print(n, mode, round(statistics.median(times), 3), checksum, flush=True)
raise SystemExit(proc.wait())
