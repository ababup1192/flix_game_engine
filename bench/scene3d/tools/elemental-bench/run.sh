#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
studio=$PWD
package="$studio/build/elemental-bench"
mkdir -p "$package/src"
ln -sfn "$studio/flix.toml" "$package/flix.toml"
ln -sfn "$studio/project.json" "$package/project.json"
ln -sfn "$studio/assets" "$package/assets"
ln -sfn "$studio/lib" "$package/lib"
if [[ -f "$studio/packages.lock" ]]; then
  cached_lock=$(mktemp "$package/.packages.lock.XXXXXX")
  cp "$studio/packages.lock" "$cached_lock"
  mv -f "$cached_lock" "$package/packages.lock"
else
  rm -f "$package/packages.lock"
fi
# Flix checks every source under src, including unused entrypoints.
# Stage a separate package so ordinary scene captures never compile the profiler.
rsync -a --delete "$studio/src/" "$package/src/"
ln -sf "$studio/tools/elemental-bench/ElementalVolumeBench.flix" "$package/src/ElementalVolumeBench.flix"
cd "$package"
case "${1:-bench}" in
  play) entrypoint=ElementalVolumeBench.play ;;
  bench) entrypoint=ElementalVolumeBench.bench ;;
  *) exit 2 ;;
esac
exec "$studio/../../bin/flix" run --entrypoint "$entrypoint"
