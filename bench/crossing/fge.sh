#!/bin/bash
set -eu
cd "$(dirname "$0")"
unset FLIX_GE_NO_VSYNC FLIX_GE_FRAME_SHOT FLIX_GE_HIDDEN
export FLIX_GE_BACKEND=webgpu FLIX_GE_MUTE=1
if [[ ${STREET:-shot} == play ]]; then
    CROSSING_SEED=${CROSSING_SEED:-$RANDOM$RANDOM} node city.mjs
elif [[ ${STREET:-shot} != run && ${STREET:-shot} != noon-run ]]; then
    export FLIX_GE_FRAME_SHOT="debug/${STREET:-shot}" FLIX_GE_HIDDEN=1
    mkdir -p "$FLIX_GE_FRAME_SHOT"
fi
exec java -XstartOnFirstThread -Xss32m -Xmx6g --enable-native-access=ALL-UNNAMED -jar artifact/crossing.jar
