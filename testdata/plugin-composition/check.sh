#!/usr/bin/env bash
# Usage: bash testdata/plugin-composition/check.sh <generated game with resolved lib>
# Copy only the dependency configuration. Never install plugins into the supplied game.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
game=$(cd "${1:?pass a generated game directory}" && pwd)
mkdir -p "$root/build"
work=$(mktemp -d "$root/build/plugin-composition-test.XXXXXX")
echo "$work"
for mode in daylight population both; do
  dir="$work/$mode"
  mkdir -p "$dir/src/Plugin" "$dir/test" "$dir/lib"
  cp "$game/flix.toml" "$dir/"
  cp -RL "$game/lib/github" "$game/lib/external" "$dir/lib/"
  for name in daylight population; do
    if [ "$mode" = both ] || [ "$mode" = "$name" ]; then
      plugin="$root/plugins/$name"
      cp "$plugin/src/Plugin.flix" "$dir/src/"
      cp "$plugin"/src/Plugin/*.flix "$dir/src/Plugin/"
      cp "$plugin"/test/*.flix "$dir/test/"
    fi
  done
  if [ "$mode" = both ]; then
    cp "$root/testdata/plugin-composition/TestComposition.flix" "$dir/test/"
  fi
  echo "$mode"
  (cd "$dir" && "$root/bin/flix" test >test.log 2>&1) || { tail -30 "$dir/test.log"; exit 1; }
  tail -1 "$dir/test.log"
done
