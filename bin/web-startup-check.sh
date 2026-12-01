#!/bin/bash
# 押す前に起動の仕事を始める頁（既定）が、押す前・すぐ押す・?fge=tapfirst の 3 通りで動くか。
# 使い方: bin/web-startup-check.sh <名前> <書き出したフォルダ> [<backend>]（backend の既定は webgpu）
#   押す前の頁（最初のコマを描き終えて最初の present の前で待ってから押す）: 最初の絵が出る・誤りと console.error（WebFs と scene3d の知らせを除く）が 0・起動の glb の上限越え（「メインで解く」の warn）が 0・
#     押す直前の起動画面の字が ready のまま・押す前に最初の present の前へ着いている
#   すぐ押す頁: 最初の絵が出る・誤りと console.error（WebFs と scene3d の知らせを除く）が 0
#   ?fge=tapfirst の頁: 最初の絵が出る・誤りと console.error（WebFs と scene3d の知らせを除く）が 0・最初の present の前の待ちは通らない（押した後に起動の合図が出る）
# WhyNot: 時間の長さを門にしない — 機械の混み具合で揺れる。測りは bin/fge web-startup で別に取る（知らせるだけ）。
set -euo pipefail
name="$1"; dir="$2"; backend="${3:-webgpu}"
fge="$(dirname "$0")/fge"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
"$fge" web-startup "$dir" --tap waiting --cpu 1 --backend "$backend" --runs 1 --out "$out/waiting.json" > /dev/null
"$fge" web-startup "$dir" --tap ready --cpu 1 --backend "$backend" --runs 1 --out "$out/ready.json" > /dev/null
"$fge" web-startup "$dir" --tap ready --cpu 1 --backend "$backend" --runs 1 --dev tapfirst --out "$out/tapfirst.json" > /dev/null
python3 - "$name" "$backend" "$out" <<'PY'
import json, re, sys
name, backend, out = sys.argv[1:4]
bad = []
def run(kind):
    return json.load(open(f"{out}/{kind}.json"))["runs"][0]
for kind in ("waiting", "ready", "tapfirst"):
    r = run(kind)
    if r.get("pageError"): bad.append(f"{kind}: 頁に誤りが出た: {r["pageError"][:200]}")
    # WebFs の知らせと scene3d の上限の知らせは、起動の順に関わらず最初の数秒で出るゲーム側の知らせ（前の順の頁でも同じ件数）。それ以外の console.error を誤りにする。
    other = [t for t in r.get("consoleErrorTexts") or [] if not re.match(r"^(WebFs fail-open: |scene3d: )", t)]
    if other: bad.append(f"{kind}: console.error {len(other)} 件: {other[0][:160]}")
    if r["tapToPresentMs"] <= 0: bad.append(f"{kind}: 押した後に最初の絵が出ていない")
    if r["backend"] != backend: bad.append(f"{kind}: {backend} で描いたと名乗っていない（{r['backend']}）")
w = run("waiting")
if w["glbMainFallbacks"] != 0: bad.append(f"waiting: 起動の glb の上限越え（メインで解く）が {w['glbMainFallbacks']} 件")
if w["phaseBeforeTap"] != "ready": bad.append(f"waiting: 押す直前の起動画面の字が ready でない（{w['phaseBeforeTap']}）")
if w["gateMinusTapMs"] is None or w["gateMinusTapMs"] >= 0: bad.append("waiting: 押す前に最初の present の前へ着いていない")
t = run("tapfirst")
if t["gateMinusTapMs"] is not None and t["gateMinusTapMs"] < 0: bad.append("tapfirst: 押す前に最初の present の前へ着いた（今の順の頁ではない）")
if bad:
    print(f"[web-startup] {name} {backend}: NG")
    for b in bad: print("  " + b)
    sys.exit(1)
print(f"[web-startup] {name} {backend}: 押す前 {w['tapToPresentMs']:.0f} ms・すぐ押す {run('ready')['tapToPresentMs']:.0f} ms・tapfirst {t['tapToPresentMs']:.0f} ms（押して→最初の絵・CPU 1 倍・誤り 0）")
PY
