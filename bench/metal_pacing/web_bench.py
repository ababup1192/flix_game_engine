"""Build TOMORI for WebGPU using the same inputs as the native load benchmark."""
import argparse
import json
import math
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

import run

OUT = run.ROOT / "build/bench-web/metal_pacing"
WORK = run.HERE / "build/web-export"


def build():
    WORK.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=WORK.parent) as tmp:
        game = Path(tmp) / "metal_pacing"
        game.mkdir()
        print("lights", run.prepare_scene(game, run.MAX_INSTANCES), flush=True)
        shutil.copyfile(run.HERE / "flix.toml", game / "flix.toml")
        for directory in ("src", "web"):
            shutil.copytree(run.HERE / directory, game / directory)
        subprocess.run([run.ROOT / "bin/fge", "export-web", game, "--out", OUT, "--work", WORK,
                        "--no-browser-check", "--draft"], cwd=run.ROOT, check=True)
    shutil.copyfile(run.ROOT / "bench/common/bench-overlay.js", OUT / "bench-overlay.js")
    index = OUT / "index.html"
    html = index.read_text()
    if html.count("</body>") != 1:
        raise ValueError("missing body in exported page")
    index.write_text(html.replace("</body>", '<script src="bench-overlay.js"></script>\n</body>'))


def summarize(data, n, frames):
    env = data["env"]
    if (not env.get("backend", "").lower().startswith("webgpu:")
            or env["canvas"] != "1920x1080" or data["viewport"] != "1920x1080"
            or env["devicePixelRatio"] != 1 or data["cpuThrottle"] != 1):
        raise ValueError(f"unexpected browser or canvas: {env}")
    result, = data["results"]
    if (result["bench"] != "tomori" or result["n"] != n or result["frames"] != frames
            or result["cpu_frames"] != frames or not 0 <= result["over25"] <= frames):
        raise ValueError("unexpected scene or incomplete sample")
    ms = result["frame_avg"]
    if (not 0 < ms <= result["frame_max"] < math.inf
            or not 0 < result["frame_p50"] <= result["frame_p95"] <= result["frame_p99"] <= result["frame_max"]
            or not 0 < result["cpu_p95"] < math.inf):
        raise ValueError("invalid frame timing")
    fps = 1000 / ms
    return dict(n=n, frames=frames, fps=round(fps, 3), p95_ms=result["frame_p95"],
                over25=result["over25"], cpu_p95_ms=result["cpu_p95"],
                stable=fps >= 59.5 and result["over25"] * 100 <= frames)


def measure(n, frames):
    debug = run.HERE / "debug"
    debug.mkdir(exist_ok=True)
    path = debug / f"web-{n}-{frames}-{time.time_ns()}.json"
    subprocess.run([run.ROOT / "bin/fge", "web-bench", OUT, "--size", "1920x1080",
                    "--query", f"fge=nosw,autostart&n={n}&frames={frames}",
                    "--wait", "45", "--out", path], cwd=run.ROOT, check=True, timeout=60,
                   stdout=subprocess.DEVNULL)
    print(path, flush=True)
    print(json.dumps(summarize(json.loads(path.read_text()), n, frames)), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", action="store_true", help="export WASM before measuring")
    parser.add_argument("--frames", type=int, default=300)
    parser.add_argument("counts", nargs="*", type=int)
    args = parser.parse_args()
    if not args.build and not args.counts:
        parser.error("specify --build or one or more instance counts")
    if not 1 <= args.frames <= 600 or any(not 1 <= n <= run.MAX_INSTANCES for n in args.counts):
        parser.error("use 1-600 frames and 1-100000 instances")
    if args.build:
        build()
    for n in args.counts:
        measure(n, args.frames)


if __name__ == "__main__":
    main()
