#!/bin/sh
# 対照: 各ケースの avoid の行を足さずに流すと forbid が緑（exit 0）に戻ることを確かめる。
#
#   sh testdata/lint/forbid/_base/without-avoid.sh
#
# 見本が赤なのは avoid の 1 行のせい（テンプレートそのものが赤ではない）ことの証し。
# 手で流す確かめで、run.sh の一覧には入れない（出力は規則の数を含み、規則を足すたびに変わるため）。
set -u
ENGINE=$(cd "$(dirname "$0")/../../../.." && pwd)
export ENGINE
ng=0
for c in "$ENGINE"/testdata/lint/forbid/*--*; do
  WORK=$(mktemp -d)
  target=$(sed -n 's|.*run.sh" "\$WORK" \([^ ]*\) .*|\1|p' "$c/cmd.txt")
  if NO_AVOID=1 sh "$ENGINE/testdata/lint/forbid/_base/run.sh" "$WORK" "$target" "$c/avoid.txt" > /dev/null 2>&1; then
    echo "ok       ${c#$ENGINE/}（avoid を外すと緑）"
  else
    echo "NG       ${c#$ENGINE/}（avoid を外しても赤）"
    ng=$((ng + 1))
  fi
  rm -rf "$WORK"
done
[ "$ng" = 0 ]
