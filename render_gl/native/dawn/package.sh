#!/bin/bash
# WhyNot: GPU を起動しない。元の配布版でも Java の型検査は通るため、リンク後の表示処理を検査する。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../../../build/dawn"
mkdir -p "$out"
cd "$1"
src=natives/build/sources/dawn
lib=jweb/webgpu/builder/build/c++/libs/dawn/mac/arm/jni/libjWebGPUarm64.dylib
git -C "$src" apply --reverse --check "$here/metal-7458.patch"
codesign --verify --strict "$lib"
# jWebGPU 0.3.4 mac_arm64 の JNI エントリ 1423 件。
symbols=$(nm -gU "$lib" | awk '$3 ~ /_Java_/ {print $3}' | LC_ALL=C sort | shasum -a 256)
[[ "${symbols%% *}" == 39d058f618645cb9ecf40e424c41eeab9714fa067c770ad2218c37b0abffdf49 ]]
otool -tvV -p __ZN4dawn6native5metal9SwapChain11PresentImplEv "$lib" |
    awk '/^__.*:$/ {n++} n==1 {print}' >present.asm
awk '/presentDrawable:/ {reserved=1} /SubmitPendingCommandBuffer/ && reserved {submitted=1}
     /msgSend\$present"?$/ {direct=1} END {exit (!submitted || direct)}' present.asm
dest=package/native/dawn-0.3.4-metal1
mkdir -p "$dest"
cp "$lib" "$dest/"
git -C "$src" show HEAD:LICENSE >"$dest/Dawn-LICENSE.txt"
cp "$src/third_party/abseil-cpp/LICENSE" "$dest/Abseil-LICENSE.txt"
cp jweb/LICENSE "$dest/jWebGPU-LICENSE.txt"
tail -44 jweb/webgpu/builder/src/main/cpp/custom/stb_image.h >"$dest/stb_image-LICENSE.txt"
jar --create --file metal.jar --date=2000-01-01T00:00:00Z -C package native
mv metal.jar "$out/fge-dawn-0.3.4-metal1.jar"
shasum -a 256 "$lib"
