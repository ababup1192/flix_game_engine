"""Run one bounded TOMORI sample on Apple Silicon, using the local Dawn fix."""
from pathlib import Path
import argparse
import hashlib
import os
import platform
import selectors
import statistics
import subprocess
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DAWN = ROOT / "build/dawn/fge-dawn-0.3.4-metal1.jar"
GAME = HERE / "artifact/metal_pacing.jar"
JAVA = ["java", "--enable-native-access=ALL-UNNAMED"]
PERIOD = 16_666_667
FRAMES = 60


def summarize(lines, paced, hud=False):
    samples = [tuple(map(int, s.split()[1:])) for s in lines if s.startswith("frame ")]
    expected = range(-90, 300) if hud else range(FRAMES)
    if [i for i, _, _ in samples] != list(expected) or "finished" not in lines:
        raise ValueError("incomplete sample")
    if any(work < 0 or work > (500_000_000 if i == -90 else 250_000_000)
           for i, work, _ in samples):
        raise ValueError("invalid frame duration")
    intervals = [b[2] - a[2] for a, b in zip(samples, samples[1:])]
    budget = PERIOD if paced else 0
    if any(dt <= 0 or dt < max(budget, work) for dt, (_, work, _) in zip(intervals, samples)):
        raise ValueError("frame limit or timestamps invalid")
    # No next start for the final frame. Use the same intervals for work, gap and rate.
    warmup = 90 if hud else 10
    times = intervals[warmup:]
    active = [work for _, work, _ in samples[warmup:-1]]
    gaps = [dt - work for dt, work in zip(times, active)]
    fastest = min(sum(times[i:i+10]) for i in range(len(times) - 9))
    result = dict(fps=1e9 / statistics.mean(times),
                  best_10_fps=10e9 / fastest,
                  interval_ms=statistics.mean(times) / 1e6,
                  median_ms=statistics.median(times) / 1e6,
                  active_ms=statistics.mean(active) / 1e6,
                  gap_ms=statistics.mean(gaps) / 1e6,
                  p95_ms=sorted(times)[(95 * len(times) - 1) // 100] / 1e6,
                  over_60hz_budget=sum(t > PERIOD for t in active))
    if paced:
        late = [dt - max(PERIOD, work) for dt, work in zip(times, active)]
        result["excess_ms"] = statistics.mean(late) / 1e6
    return result


def offscreen_result(lines, count, every_frame=False):
    rows = [s.split() for s in lines if s.startswith("result frames ")]
    lit = [int(s.split()[1]) for s in lines if s.startswith("lit ")]
    progress = [int(s.split()[1]) for s in lines if s.startswith("frame ")]
    reads = [s for s in lines if s.startswith("readbacks ")]
    if reads != [f"readbacks {count if every_frame else 1}"]:
        raise ValueError("unexpected number of readbacks")
    if (len(rows) != 1 or len(lit) != 2 or min(lit) < 1 or "finished" not in lines
            or progress != list(range(-30, count, 10))):
        raise ValueError("missing offscreen frames or readback")
    _, _, n, unit, elapsed, label, readback = rows[0]
    if unit != "ns" or label != "readback_ns":
        raise ValueError("unexpected offscreen timing fields")
    elapsed, readback = int(elapsed), int(readback)
    if int(n) != count or not 0 < readback < elapsed or readback > 250_000_000:
        raise ValueError("invalid offscreen timing")
    return dict(fps=1e9 * count / elapsed, total_ms=elapsed / 1e6,
                interval_ms=elapsed / count / 1e6, readback_ms=readback / 1e6)


def measure(cmd, env, log):
    with selectors.DefaultSelector() as selector, subprocess.Popen(
        cmd, cwd=HERE, env=env, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, bufsize=0
    ) as proc:
        try:
            selector.register(proc.stdout, selectors.EVENT_READ)
            started = time.monotonic()
            deadline = started + 8
            pending = b""
            while True:
                left = min(deadline, started + 15) - time.monotonic()
                if left <= 0 or not selector.select(left):
                    raise TimeoutError("no progress")
                chunk = os.read(proc.stdout.fileno(), 32768)
                if not chunk:
                    break
                log.write(chunk)
                log.flush()
                *lines, pending = (pending + chunk).split(b"\n")
                for line in lines:
                    if line.startswith(b"frame "):
                        deadline = time.monotonic() + 1.35
                    if any(x in line.lower() for x in (b"timeout", b"validation error",
                            b"exception", b"device lost", b"getcurrenttexture", b"immediate ")):
                        raise RuntimeError(line.decode(errors="replace"))
            if proc.wait(timeout=2):
                raise RuntimeError("abnormal exit")
        finally:
            if proc.poll() is None:
                proc.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=("60", "fifo", "hud", "immediate", "offscreen"), default="60",
                        help="60 fps (default), FIFO, FIFO with Metal HUD, without VSync (risk of macOS freeze), or offscreen")
    parser.add_argument("--count", type=int, help="offscreen frames after 30 warm-up frames (1-300, default 60)")
    parser.add_argument("--read-every-frame", action="store_true",
                        help="synchronously read each offscreen frame without encoding or writing images")
    args = parser.parse_args()
    mode = args.mode
    if args.read_every_frame and mode != "offscreen":
        parser.error("--read-every-frame requires --mode offscreen")
    if args.count is not None and (mode != "offscreen" or not 1 <= args.count <= 300):
        parser.error("--count requires --mode offscreen and a value from 1 to 300")
    paced = mode == "60"
    if (platform.system(), platform.machine()) != ("Darwin", "arm64"):
        raise SystemExit("Apple Silicon macOS required")
    if not DAWN.is_file() or not GAME.is_file():
        raise SystemExit("Build local Dawn and metal_pacing.jar first (see README.md)")
    debug = HERE / "debug"
    debug.mkdir(exist_ok=True)
    # build-fatjar can omit the local Metal resource. Check the exact runtime classpath.
    cp = os.pathsep.join(map(str, (DAWN, GAME)))
    check = ROOT / "render_gl/native/dawn/MetalLoadCheck.java"
    env = {k: v for k, v in os.environ.items() if not k.startswith("FLIX_GE_")}
    env.update(FLIX_GE_BACKEND="webgpu", FLIX_GE_MUTE="1", TOMORI_PACING="guarded", TOMORI_RATE=mode)
    if mode == "immediate":
        env["FLIX_GE_NO_VSYNC"] = "1"
    if mode == "offscreen":
        env["COUNT"] = str(args.count or 60)
        env["TOMORI_READ_EVERY_FRAME"] = "1" if args.read_every_frame else "0"
    native = debug / "preflight"
    subprocess.run(["javac", "-proc:none", "-d", str(debug), "-cp", cp, str(check)],
                   check=True, timeout=15, env=env)
    subprocess.run(JAVA + ["-Djava.awt.headless=true", "-cp", cp + os.pathsep + str(debug),
                           "fge.webgpu.dawn.MetalLoadCheck",
                           "fixed", str(native)], check=True, timeout=15, env=env)
    print("JNI", hashlib.sha256((native / "libjWebGPUarm64.dylib").read_bytes()).hexdigest())
    label = "readback" if args.read_every_frame else mode
    path = debug / f"frames-{label}-{time.time_ns()}.log"
    print(path, flush=True)
    if mode == "hud":
        env.update(MTL_HUD_ENABLED="1", MTL_HUD_LOG_ENABLED="1",
                   MTL_HUD_ELEMENTS="layersize,layerscale,fps,frameinterval,gputime,presentdelay,framenumber",
                   OS_ACTIVITY_DT_MODE="YES")
    with path.open("xb") as log:
        measure(JAVA + ["-XstartOnFirstThread", "-Xss32m", "-Xmx3g", "-cp", cp, "Main"], env, log)
    lines = path.read_text().splitlines()
    if ("instances 12329" not in lines
            or "Framebuffer size: 1920x1080" not in lines
            or not any(s.startswith("[backend] webgpu: Dawn Metal") for s in lines)):
        raise ValueError("unexpected scene, framebuffer or backend")
    if mode == "offscreen":
        result = offscreen_result(lines, args.count or 60, args.read_every_frame)
    else:
        if f"paced {str(paced).lower()}" not in lines:
            raise ValueError("wrong pacing mode")
        result = summarize(lines, paced, hud=mode == "hud")
    for name, value in result.items():
        print(f"{name} {value:.4f}")


if __name__ == "__main__":
    main()
