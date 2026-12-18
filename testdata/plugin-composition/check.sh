#!/usr/bin/env bash
# Usage: bash testdata/plugin-composition/check.sh <generated game with resolved lib> [--combined]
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
names=()
for file in "$root"/plugins/*/plugin.json; do
  name=${file%/*}
  names+=("${name##*/}")
done
modes=("${names[@]}" all)
if [ "${2:-}" = --combined ]; then modes=(all); fi
mkdir "$work/lib"
cp -RL "$game/lib/github" "$game/lib/external" "$work/lib/"
for mode in "${modes[@]}"; do
  dir="$work/$mode"
  mkdir -p "$dir/src/Plugin" "$dir/test" "$dir/lib"
  cp "$game/flix.toml" "$dir/"
  ln -s "$work/lib/github" "$work/lib/external" "$dir/lib/"
  echo '{}' > "$dir/project.json"
  for name in "${names[@]}"; do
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
