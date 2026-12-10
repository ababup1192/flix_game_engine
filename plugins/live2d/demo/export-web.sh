#!/bin/bash
# Live2D Web デモ書き出しラッパー:
#   1. bin/fge export-web で TeaVM Wasm + HTML/JS/WebP を書き出す（--no-browser-check で Core 注入前の失敗を回避）
#   2. ローカル配置済みの live2dcubismcore.min.js を出力ディレクトリへコピー
#   3. index.html に <script src="live2dcubismcore.min.js"></script> を差し込む
#
# 使い方:
#   plugins/live2d/demo/export-web.sh [出力ディレクトリ（既定: plugins/live2d/demo/build/web）]
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
DEMO="$ROOT/plugins/live2d/demo"
OUT="${1:-$DEMO/build/web}"
CORE_JS="${LIVE2D_WEB_CORE_JS:-$DEMO/vendor/live2d/web/live2dcubismcore.min.js}"

if [ ! -f "$CORE_JS" ]; then
  echo "[live2d-export-web] エラー: live2dcubismcore.min.js が見つかりません: $CORE_JS" >&2
  echo "  Cubism SDK for Web (https://www.live2d.com/sdk/download/web/) をダウンロード・展開し、" >&2
  echo "  plugins/live2d/setup-sdk.sh plugins/live2d/demo で配置してください。" >&2
  exit 1
fi

"$ROOT/bin/fge" export-web "$DEMO" --out "$OUT" --no-browser-check

cp "$CORE_JS" "$OUT/live2dcubismcore.min.js"
perl -0pi -e 's|</head>|<script src="live2dcubismcore.min.js"></script>\n</head>|' "$OUT/index.html"
grep -q 'live2dcubismcore.min.js' "$OUT/index.html" || {
  echo "[live2d-export-web] index.html に </head> が無く script を差し込めませんでした" >&2
  exit 1
}

echo "[live2d-export-web] 書き出し完了: $OUT"
