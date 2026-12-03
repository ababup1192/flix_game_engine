#!/bin/bash
# ブラウザ版の wasm に、ShaderDoc の式の前段（ShaderJson.Internal.Expr*：字の区切り・型・木への開き・括り出し）が 1 本も無いか。
# 使い方: bin/web-shader-expr-check.sh <名前> <書き出したフォルダ>
#   どれかの関数が残っていれば exit 1（書き出しが shader.json を木の JSON に開いて束に入れるので、ブラウザ版は前段を辿らない）。
# WhyNot: 大きさの門（web-size-check）に任せない — 前段は brotli で約 61 KB あり、shader.json を読まないゲームでは大きさに出ない。
set -euo pipefail
name="$1"; dir="$2"
fge="$(dirname "$0")/fge"
found=$("$fge" wasm-size "$dir" --by module | awk '{ print $2 }' | grep -E '^ShaderJson\.Internal\.Expr' || true)
if [ -n "$found" ]; then
  echo "[web-shader-expr] $name: wasm に式の前段が残っている: $(echo "$found" | tr '\n' ' ')"
  echo "  次: build/engine_full_web/src に engine の ShaderJson/Internal/ExprStage.flix が残っていないか見る（make sync-engine-full-web が engine_web の素通しの版と入れ替える）"
  exit 1
fi
echo "[web-shader-expr] $name: 式の前段の関数 0 本"
