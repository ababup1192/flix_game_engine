#!/bin/bash
# 出す版のブラウザ版に、実機の telemetry（bin/fge export-web --telemetry が入れる物）が 1 つも混ざっていないか。
# 使い方: bin/web-telemetry-tree-check.sh <名前> <書き出したフォルダ>
#   wasm の関数名に RemoteDebug の実行器・Flow の読み手・telemetry の組が 1 本でもあるか、頁に fge-telemetry.js や telemetry の字が残っていれば exit 1。
# WhyNot: 大きさの門（web-size-check）に任せない — telemetry の組は +11%（RemoteDebug の実行器込み）だが、混ざり方が部分的だと +3% の内に隠れる。
#   TeaVM は閉包の class を new に届く時だけ入れるので、WebLayer.devTools() が実行時の旗で組を選ぶ形に戻ると、出す版にも入る。名前で 0 本を見る。
set -euo pipefail
name="$1"; dir="$2"
fge="$(dirname "$0")/fge"
found=$("$fge" wasm-size "$dir" --by def --top 100000 | awk '{ print $2 }' \
  | grep -E '^(App\.RemoteDebug\.|Flow\.Parse\.|Flow\.runLine|App\.Internal\.DevTools\.(telemetryOf|pollPage|telemetryFrame|diagnosticsOffRequest|diagnosticsOnRequest|jsonText|nsToMs)|App\.DevTools\.browserWithTelemetry|WebLayer\.(devToolsTelemetry|takeRemote))' || true)
if [ -n "$found" ]; then
  echo "[web-telemetry-tree] $name: wasm に telemetry の組か RemoteDebug の実行器が残っている: $(echo "$found" | head -12 | tr '\n' ' ')"
  echo "  次: WebLayer.devTools() / App.DevTools.none() から telemetryOf・handleRemote へ届く所を探す（bin/fge wasm-size $dir --by name --grep <名前>）"
  exit 1
fi
if [ -e "$dir/fge-telemetry.js" ] || grep -q 'fge-telemetry\|fgeTelemetry' "$dir/index.html" "$dir/fge-web.js" 2>/dev/null || grep -q '"telemetry"' "$dir/bundle.json"; then
  echo "[web-telemetry-tree] $name: 出す版の頁に telemetry の物が残っている（fge-telemetry.js・index.html の script・bundle.json の telemetry）"
  echo "  次: bin/fge export-web を --telemetry 無しで書き出し直す"
  exit 1
fi
echo "[web-telemetry-tree] $name: telemetry の組と RemoteDebug の実行器の関数 0 本・頁に fge-telemetry.js 無し"
