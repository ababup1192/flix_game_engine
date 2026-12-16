"""Crest17 の保存済み web-perf 出力を集計する。エンジンのルートで実行。"""
from collections import Counter, defaultdict
from pathlib import Path
import csv
import json
import re

ROOT = Path("build/crest17")
# 上から最初に一致するスタックだけに帰属する。末尾呼び出しで親が消える場合も別名を拾う。
GROUPS = [
    ("Group", "Render3d.ScenePlan.groupScenesWith"),
    ("Plan", "Render3d.ScenePlan.planScenes"),
    ("Instances", "Render3d.GlRows.Instancing.uploadInto", "Render3d.GlRows.Instancing.upload"),
    ("List", "Render3d.SceneList.buildScenePasses"),
    ("Prepare", "RenderPaint.GlPaint.prepareScenes"),
    ("Bind", "Render3d.GlMaterial.bindMaterial"),
    ("Color", "Render3d.GlColorPass.drawColorRows"),
    ("Upload", "Render3d.GlRows.uploadRows"),
    ("SceneOther", "Render3d.GlRenderer.drawSceneTo"),
    ("Render", "RenderFrame.Internal.GlRows.renderPass"),
    ("Submit", "RenderPaint.GlPaint.submitFrame"),
    ("Pass", "Render.Internal.PassReads.resolveReusing", "Render.Internal.PassReads.resolveWith"),
    ("Post", "PostStack.buildReusing"),
    ("View", "App.Internal.Paint.sceneLayers"),
    ("Paint", "App.Internal.Paint.buildPainted"),
    ("Items", "App.Internal.Paint.submitGpuItemsWith"),
    ("Step", "App.Internal.Runner.fastStep"),
    ("GC", "(garbage collector)"),
    ("Input", "App.Internal.Runner.readFrameWith"),
    ("Present", "Platform.Eff$Window::presentFrame"),
    ("OtherApp", "App.Internal.Paint.submitPainted", "App.Internal.Paint.renderPasses",
     "App.Internal.Paint.preloadAndCover", "App.Internal.AutoPreload.settle"),
    ("Rest",),
]


def names(file):
    stream = iter(file.read_bytes())

    def number():
        result = 0
        for shift in range(0, 35, 7):
            byte = next(stream)
            result |= (byte & 127) << shift
            if byte < 128:
                return result
        raise ValueError("不正な LEB128")

    if next(stream) != 1:
        raise ValueError("WASM function names が必要です")
    number()
    result = {}
    for _ in range(number()):
        index = number()
        result[index] = bytes(next(stream) for _ in range(number())).decode()
    return result


def analyze(tag):
    stats = json.loads((ROOT / (tag + ".json")).read_text())
    profile = json.loads((ROOT / (tag + ".cpuprofile")).read_text())
    wasm = names((Path("build/crest16/after") if tag == "baseline" else ROOT / tag) / "classes.names")
    labels, parents = {}, {}
    for node in profile["nodes"]:
        label = node["callFrame"]["functionName"]
        match = re.fullmatch(r"wasm-function\[(\d+)\]", label)
        if match:
            label = wasm[int(match[1])]
        label = label.split("$flix_game_engine.")[-1].replace("@caller", "")
        labels[node["id"]] = re.sub(r"\.Def\$([^:$]+).*", r".\1", label)
        for child in node.get("children", []):
            parents[child] = node["id"]

    samples = Counter()
    for i, dt in zip(profile["samples"], profile["timeDeltas"][1:]):
        if labels[i] not in {"(idle)", "(program)"}:
            samples[i] += dt
    total = sum(samples.values())
    if abs(total / 1000 - stats["profiledBusyMs"]) > 0.01:
        raise ValueError("web-perf と合計時間が一致しません")
    counts = defaultdict(Counter)
    for i, dt in samples.items():
        stack = set()
        leaf = labels[i]
        while i in parents:
            stack.add(labels[i])
            i = parents[i]
        group = next((g for g, *keys in GROUPS if not stack.isdisjoint(keys)), "Rest")
        row = counts[group]
        row["cpu"] += dt
        for key in ("RecordExtend", "RedBlackTree", "IdentityCache", "wasm-to-js"):
            if key in leaf:
                row[key] += dt
        if "wasm-to-js" in stack:
            row["bridgeIncl"] += dt
    if sum(c["cpu"] for c in counts.values()) != total:
        raise ValueError("分類に漏れがあります")
    for group, *_ in GROUPS:
        row = counts[group]
        yield [tag, group, round(row["cpu"] * 100 / total, 3)] + [
            round(row[k] / (1000 * stats["raf"]["cpuFrames"]), 6)
            for k in ("cpu", "RecordExtend", "RedBlackTree", "IdentityCache", "wasm-to-js", "bridgeIncl")]


if __name__ == "__main__":
    with Path(__file__).with_suffix(".csv").open("w", newline="") as out:
        writer = csv.writer(out, lineterminator="\n")
        writer.writerow(["build", "phase", "percent", "ms_per_frame", "record_self_ms", "tree_self_ms",
                         "identity_self_ms", "bridge_self_ms", "bridge_inclusive_ms"])
        for version in ("baseline", "after", "final"):
            writer.writerows(analyze(version))
