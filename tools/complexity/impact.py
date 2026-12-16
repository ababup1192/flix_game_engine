"""Compare paired web-perf trials or loop counts at different input sizes."""
import argparse
import json
import math
from pathlib import Path
from statistics import median
from itertools import combinations


def compare(pairs, target):
    # Pair by trial, not by frame. Adjacent frames share the same process.
    if not pairs or not math.isfinite(target) or target <= 0:
        raise ValueError("positive target and paired trials required")
    settings = None
    deltas, controls, variants = [], [], []
    for a, b in pairs:
        for run in (a, b):
            config = tuple(run.get(k) for k in
                           ("chrome", "viewport", "inputs", "cpuThrottle", "uncapped"))
            if settings is None:
                settings = config
            if settings != config or run.get("profiledBusyMs") or run.get("heapSampleBytesPerFrame"):
                raise ValueError("mixed conditions or instrumented CPU/heap report")
            raf = run["raf"]
            if raf["cpuFrames"] < 1 or not math.isfinite(raf["cpuMean"]) or raf["cpuMean"] <= 0:
                raise ValueError("missing CPU samples")
        x, y = (r["raf"]["cpuMean"] for r in (a, b))
        controls.append(x)
        variants.append(y)
        deltas.append(x - y)
    # Distribution-free sign test, two-sided, excluding ties.
    pos = sum(v > 0 for v in deltas)
    n = sum(v != 0 for v in deltas)
    tail = sum(math.comb(n, k) for k in range(min(pos, n-pos)+1))
    p = min(1, 2 * tail / (2**n))
    return dict(controlMs=median(controls), variantMs=median(variants),
                pairedDeltaMs=deltas, medianDeltaMs=median(deltas),
                rangeMs=[min(deltas), max(deltas)], signTestP=p,
                direction="inconclusive" if p >= .05 else
                ("faster" if median(deltas) > 0 else "slower"),
                requiredSavingMs=max(0, median(controls)-target),
                remainingGapMs=max(0, median(variants)-target))


def scaling(runs):
    result = {}
    for name in sorted(set.intersection(*(set(r) for r in runs))):
        points = []
        for run in runs:
            row = run[name]
            c, x, y = (row[k] for k in ("Calls", "Input", "Iterations"))
            if any(type(i) is not int for i in (c,x,y)) or c <= 0 or min(x,y) < 0:
                raise ValueError(name)
            points.append((x/c, y/c))
        slopes = [math.log(y2/y1)/math.log(x2/x1)
                  for (x1,y1),(x2,y2) in combinations(sorted(points),2)
                  if x2 > x1 > 0 and min(y1,y2) > 0]
        result[name] = dict(inputAndIterationsPerCall=points,
                            observedExponent=median(slopes) if slopes else None)
    if not result:
        raise ValueError("no overlapping definitions")
    return result


def read(path):
    return json.loads(Path(path).read_text())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--pair", nargs=2, action="append", metavar=("CONTROL", "VARIANT"))
    mode.add_argument("--counts", nargs="+")
    parser.add_argument("--target", type=float, default=3.0)
    args = parser.parse_args()
    if args.counts and len(args.counts)<2:
        parser.error("supply at least two input sizes")
    output = (scaling([read(f) for f in args.counts]) if args.counts else
              compare([(read(a),read(b)) for a,b in args.pair],args.target))
    print(json.dumps(output, indent=2, allow_nan=False))
