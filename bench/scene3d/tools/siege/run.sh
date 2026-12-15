#!/bin/bash
# Run from a checkout with engine_full synchronized (make sync-engine-full).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../../.."
root=$PWD
mkdir -p build
out=$(mktemp -d "$root/build/siege.XXXXXX")
echo "Output: $out"
cp -RL engine_full/{src,lib,flix.toml} "$out/"
cp -R bench/scene3d/{assets,project.json} "$out/"
cp -RL bench/scene3d/src "$out/src/studio"
# Compile the local engine and scene together; the fge package mount isn't used.
python3 - "$out" <<'PY'
from pathlib import Path
import re
import sys
for p in (Path(sys.argv[1]) / "src/studio").rglob("*.flix"):
    text = re.sub(r"(?m)^\s*use fge::\{[^}]*\}\s*", "\n", p.read_text())
    text = text.replace("use fge::Clock", "").replace("use fge::LwjglLayer", "")
    p.write_text(text.replace("use fge::ShaderDoc.", "use ShaderDoc."))
PY
cp "$here/Siege.flix" "$out/src/"
mkdir -p "$out/jvm" "$out/lib/external"
javac -d "$out/jvm" "$here/Crowd.java" "$here/CheckCrowd.java" "$here/GridSample.java"
jar cf "$out/lib/external/siege.jar" -C "$out/jvm" siege/Crowd.class -C "$out/jvm" siege/GridSample.class
printf '\n"siege.jar" = "url:file://%s/lib/external/siege.jar"\n' "$out" >> "$out/flix.toml"
export FLIX_GE_GPU_TIMER=1 FLIX_GE_GPU_TIMER_EVERY=1
cd "$out"
run_scene() {
    "$root/bin/flix" run --entrypoint "Siege.$1" > "$1.log" 2>&1 || { tail -30 "$1.log"; exit 1; }
    grep -q '^ERRORS 0$' "$1.log" || { tail -10 "$1.log"; exit 1; }
}
case "${1:-}" in
    grid)
        cp "$here/SiegeGrid.flix" src/
        "$root/bin/flix" run --entrypoint SiegeGrid.measure >grid.log 2>&1 || { tail -30 grid.log; exit 1; }
        python3 - <<'PY'
from statistics import median
from pathlib import Path
rows = [list(map(int,line.split()[1:])) for line in Path("grid.log").read_text().splitlines() if line.startswith("GRID ")]
for frame in (120,960,2250):
    samples = [r for r in rows if r[0]==frame]
    if len(samples)!=100:
        raise ValueError(f"Incomplete grid sample {frame}")
    print(f"Frame {frame}, {samples[0][1]} pairs, Java {median(r[2] for r in samples)/1e6:.3f} ms, SpatialGrid {median(r[3] for r in samples)/1e6:.3f} ms")
PY
        exit 0 ;;
    throughput)
        run_scene throughput
        grep -q '^WALL ' throughput.log
        python3 "$here/report.py" "$out" throughput | tee results.txt
        exit 0 ;;
esac
run_scene measure
python3 "$here/report.py" "$out" | tee results.txt
if [ "${1:-}" = film ]; then
    run_scene film
    bash "$here/encode.sh" "$out"
fi
