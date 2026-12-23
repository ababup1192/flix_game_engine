#!/bin/sh
# 今までの呼び方（engine・ゲームのフォルダ・DEST・SRC の順）を bin/fge web-pages-stage へ渡す。中身は go/internal/webpages。
# usage: web-pages-stage.sh <engine> <ゲームのフォルダ> <DEST> [SRC]   環境変数 AUDIO・BRANCH・PAGES_WT・NO_BROWSER_CHECK
set -eu
engine=$(cd "$1" && pwd)
src=${4:-}
if [ -n "$src" ]; then src=$(cd "$src" && pwd); fi
cd "$2"
fge=bin/fge
"$fge" --list 2>/dev/null | grep -qx tape-publish || fge="$engine/bin/fge"
ENGINE="$engine" exec "$fge" web-pages-stage "DEST=${3:-}" "SRC=$src" "AUDIO=${AUDIO:-}" "BRANCH=${BRANCH:-}" \
	"PAGES_WT=${PAGES_WT:-}" "NO_BROWSER_CHECK=${NO_BROWSER_CHECK:-}"
