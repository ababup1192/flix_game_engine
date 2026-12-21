#!/usr/bin/env bash
# make gl-jar の後、JDK 21 以上と Dawn 用 native jar のある環境で実行。
set -eu
cd "$(dirname "$0")/../.."
classes=$(mktemp -d)
fixture="$classes/visibility"
node -e 'require("./tools/river/build.cjs").build(process.argv[1], {
  origin:[-2,-2], size:[4,4], density:16, motion:{force:"vec3f(0.)"},
  compactDispatch:true, resolveCulling:{y:[-2,1]}
})' "$fixture"
export RIVER_VISIBILITY="$fixture"
trap 'rm -f "$fixture/"{channel.png,capillaries.png,manifest.json,step.wgsl,resolve.wgsl}; rmdir "$fixture"; rm -f "$classes/Check.class" "$classes/Bake.class"; rmdir "$classes"' EXIT
cp="$classes:build/gl-jar/deps/*:lib/external/*"
cache=${FGE_MAVEN_CACHE:-lib/cache}
while IFS= read -r jar; do cp="$cp:$jar"; done < <(find -L "$cache" -name '*desktop-jni*.jar')
javac --release 21 -cp "$cp" -d "$classes" bench/river_gpu/{Check,Bake}.java
flags=()
if [[ $(uname) == Darwin ]]; then flags+=(-XstartOnFirstThread); fi
java "${flags[@]}" -cp "$cp" Check
if [[ $# == 1 ]]; then java "${flags[@]}" -cp "$cp" Bake "$1"; fi
