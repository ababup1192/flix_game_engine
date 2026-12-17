#!/usr/bin/env bash
# Usage: bash testdata/plugin-composition/check.sh <generated game with resolved lib>
# Copy only the dependency configuration. Never install plugins into the supplied game.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
game=$(cd "${1:?pass a generated game directory}" && pwd)
# スターターに同梱するプラグインを更新し忘れない。
for path in src/Plugin/{ThirdPerson,FollowCamera}.flix test/TestPluginThirdPerson.flix; do
  cmp "$root/plugins/third-person/$path" "$root/templates/game-starter-3d/$path"
done
mkdir -p "$root/build"
work=$(mktemp -d "$root/build/plugin-composition-test.XXXXXX")
echo "$work"
for mode in grid-ray profile-mesh daylight population water-surface third-person mesh-motion spline-sweep all; do
  dir="$work/$mode"
  mkdir -p "$dir/src/Plugin" "$dir/test" "$dir/lib"
  cp "$game/flix.toml" "$dir/"
  cp -RL "$game/lib/github" "$game/lib/external" "$dir/lib/"
  echo '{}' > "$dir/project.json"
  for name in grid-ray profile-mesh daylight population water-surface third-person mesh-motion spline-sweep; do
    if [ "$mode" = all ] || [ "$mode" = "$name" ]; then
      set -- plugin add "$name" --engine "$root"
      if [ -f "$root/plugins/$name/example.flix" ]; then set -- "$@" --example; fi
      (cd "$dir" && "$root/bin/fge" "$@")
    fi
  done
  if [ "$mode" = all ]; then
    cp "$root/testdata/plugin-composition/"Test*.flix "$dir/test/"
  fi
  echo "$mode"
  (cd "$dir" && "$root/bin/flix" test >test.log 2>&1) || { tail -30 "$dir/test.log"; exit 1; }
  tail -1 "$dir/test.log"
done
