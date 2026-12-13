#!/bin/bash
# WhyNot: jWebGPU は Dawn を静的リンクするため、Dawn の dylib だけを交換しても反映されない。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../.."
[[ $(uname -sm) == 'Darwin arm64' ]] || { echo "macOS arm64 が必要です" >&2; exit 1; }
for tool in cmake ninja git jar; do command -v "$tool" >/dev/null; done
mkdir -p build/dawn
work=$(mktemp -d "$PWD/build/dawn/build.XXXXXX")
echo "Dawn build: $work"
cd "$work"

checkout() {
    git clone --depth 1 --single-branch --branch "$2" "$1" "$3"
    test "$(git -C "$3" rev-parse HEAD)" = "$4"
}
checkout https://github.com/xpenatan/dawn-natives.git dawn-7458 natives 1b41d8c9122766c5f73eaa0ae155de4859fa34d3
checkout https://github.com/xpenatan/jWebGPU.git 0.3.4 jweb d037fe44f481af39e70751a45a626a6ce08a0213
src=natives/build/sources/dawn
git clone --depth 1 --branch chromium/7458 --single-branch --filter=blob:none --sparse https://dawn.googlesource.com/dawn "$src"
git -C "$src" sparse-checkout set --no-cone /CMakeLists.txt /DEPS /LICENSE cmake src include third_party /build build_overrides generator tools
test "$(git -C "$src" rev-parse HEAD)" = d952ec49e3d4b719c7196cfcb7d2a25b6c8b070d
git -C "$src" apply "$here/metal-7458.patch"
export PYTHONPATH="$work/$src/generator"
cmake -G Ninja -S natives/native -B cmake-out -DCMAKE_BUILD_TYPE=Release \
    -DDAWN_NATIVES_DAWN_SOURCE_DIR="$work/$src" -DDAWN_NATIVES_STAGE_DIR="$work/stage" \
    -DCMAKE_OSX_ARCHITECTURES=arm64
ninja -C cmake-out -j2 stage_dawn_natives
# WhyNot: webgpu_download_macos_aarch64_dawn はここで組んだ lib を配布版で上書きする。
mkdir -p jweb/webgpu/download/build
cp -R stage jweb/webgpu/download/build/dawn-natives-macos-arm64
(
    cd jweb
    bash gradlew --no-daemon --max-workers 1 -Dorg.gradle.jvmargs="-Xmx1400m -XX:ActiveProcessorCount=2" \
        :webgpu:download:webgpu_download_glfw_windows
    bash gradlew --no-daemon --max-workers 1 -Dorg.gradle.jvmargs="-Xmx1400m -XX:ActiveProcessorCount=2" \
        :webgpu:builder:jParser_build_macArm_jni_dawn
)
bash "$here/package.sh" "$work"
