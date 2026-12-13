#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
testdir=$(mktemp -d "$PWD/build/dawn/check.XXXXXX")
cache=lib/cache/https/repo1.maven.org/maven2/com/github/xpenatan
runtime=$cache/jParser/runtime-desktop-jni_mac_arm64/1.2.8/runtime-desktop-jni_mac_arm64-1.2.8.jar
stock=$cache/jWebGPU/webgpu-desktop-jni-dawn_mac_arm64/0.3.4/webgpu-desktop-jni-dawn_mac_arm64-0.3.4.jar
fixed=lib/external/fge-dawn-0.3.4-metal1.jar
gl=(lib/external/fge-gl-*.jar)
test "${#gl[@]}" = 1
cp="$testdir:${gl[0]}:build/gl-jar/deps/*:$runtime"
javac -proc:none --release 17 -cp "$cp" -d "$testdir" render_gl/native/dawn/MetalLoadCheck.java
check() {
    java -Djava.awt.headless=true --enable-native-access=ALL-UNNAMED -cp "$cp:$2" \
        fge.webgpu.dawn.MetalLoadCheck "$1" "$testdir/$1"
}
check stock "$stock"
check fixed "$stock:$fixed"
check fixed "$fixed:$stock"
