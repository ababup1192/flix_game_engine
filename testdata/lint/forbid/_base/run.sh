#!/bin/sh
# forbid の負の見本の共通の走らせ手。テンプレートの写しに avoid の 1 行だけをファイルの先頭に足して forbid を流す（行番号がテンプレートの長さに引きずられない）。
#
#   run.sh <作業先> <足す先のファイル（作業先からの相対）> <avoid の 1 行を書いたファイル>
#
# 環境変数 ENGINE（このリポの根）が要る。NO_AVOID=1 なら avoid の行を足さない
# （「足した行を外すと緑に戻る」ことを確かめる対照の走らせ方）。
#
# WhyNot: ケースのフォルダにテンプレートの写しを置かず、走らせるたびに templates/game-starter から組むのは、
# 1 ケースごとに 96 KB の写しが十数個並ぶのと、テンプレートが変わった時に見本だけ古いまま緑になるのを避けるため。
# whenProject を満たす行を手で足さない（足すと、テンプレートで規則が効かない事が見本で隠れる）。
set -eu
W=$1
target=$2
avoid=$3
T=$ENGINE/templates/game-starter
mkdir -p "$W/bin/lint-rules"
cp -R "$T/src" "$W/src"
for f in flix.toml project.json Makefile; do cp "$T/$f" "$W/$f"; done
cp "$ENGINE/bin/lint-rules/forbid.json" "$W/bin/lint-rules/forbid.json"
if [ -z "${NO_AVOID:-}" ]; then
  mkdir -p "$(dirname "$W/$target")"
  touch "$W/$target"
  cat "$avoid" "$W/$target" > "$W/avoid.tmp"
  mv "$W/avoid.tmp" "$W/$target"
fi
cd "$W"
if [ -f "$target" ]; then
  "$ENGINE/bin/fge" forbid --root . "$target"
else
  "$ENGINE/bin/fge" forbid --root .
fi
