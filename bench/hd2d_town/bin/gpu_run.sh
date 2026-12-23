#!/bin/bash
# GPU（隠しウィンドウ）で町を描く: build = 町が出来ていく動画のコマを <出力のフォルダ>/frame-N.png へ・bench = 1 コマの重さを測る。
# usage: bin/gpu_run.sh build|walk|final <出力のフォルダ> | bin/gpu_run.sh bench <ログ>（walk = 地図の walk の台本で歩いて止まる場面・final = 通しの台本 assets/final.json の HD2D_FRAME_FROM から 64 コマ）   （環境変数 POST・SHADOW・FLIX_GE_BACKEND はそのまま通る）
# 上限 LIMIT 秒（既定 900）を超えたら終了を頼み、GPU とウィンドウの後片付けを待つ。
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
mode=$1; out=$2
engine=$(cd ../.. && pwd)
limit=${LIMIT:-900}
"$engine/bin/headless-run" --build-only > /tmp/hd2d_gpu_build.log 2>&1 || { tail -20 /tmp/hd2d_gpu_build.log; exit 1; }
if [ "$mode" = build ] || [ "$mode" = walk ] || [ "$mode" = final ]; then
  rm -rf "$out"; mkdir -p "$out"
  export FLIX_GE_FRAME_SHOT="$out"
  log="$out/run.log"
else
  unset FLIX_GE_FRAME_SHOT
  log="$out"
fi
export FLIX_GE_HIDDEN=1 FLIX_GE_MUTE=1 FLIX_GE_FIXED_DT=0.03333333333333333 HD2D_MODE="$mode"
[ "$mode" = bench ] && { unset FLIX_GE_FIXED_DT; export FLIX_GE_NO_VSYNC=1; }
# WhyNot: 上限で KILL しない — 描画中の java を強制終了すると、macOS の WindowServer が落ちて全アプリが閉じることがある。
perl "$engine/bin/window-run.pl" --timeout "$limit" -- "$engine/bin/headless-run" --window main > "$log" 2>&1
code=$?
[ "$code" = 124 ] && echo "[gpu_run] ゲームの終了を確かめられない。閉じてから次を起動する（ログ $log）" >&2
echo "[gpu_run] 終わり（コード $code）・残ったプロセス: $(pgrep -f 'bench/hd2d_town.*headless' | wc -l | tr -d ' ')"
exit $code
