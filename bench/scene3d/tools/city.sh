#!/bin/bash
set -eu
cd "$(dirname "$0")/../../.."
make sync-layers
root=$PWD
mkdir -p "$root/build"
work=$(mktemp -d "$root/build/city.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp -R .layers/render_gl/{src,lib,flix.toml} "$work/"
cp bench/scene3d/tools/CityBench.flix "$work/src/"
cd "$work"
export FLIX_GE_GPU_TIMER=1 FLIX_GE_GPU_TIMER_EVERY=1
"$root/bin/flix" run --entrypoint CityBench.measure
