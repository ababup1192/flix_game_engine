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
exec "$(dirname "$0")/fge" web-startup "$dir" --check "$name" --backend "$backend"
