#!/bin/bash
set -eu
cd "$(dirname "$0")"
unset FLIX_GE_NO_VSYNC
export FLIX_GE_BACKEND=webgpu FLIX_GE_MUTE=1
if [ "${STREET:-}" = film ]; then
    mkdir -p debug/fge
    export FLIX_GE_FRAME_SHOT=debug/fge FLIX_GE_HIDDEN=1
fi
if [ "${STREET:-}" = tail ]; then
    mkdir -p debug/tail
    export FLIX_GE_FRAME_SHOT=debug/tail FLIX_GE_HIDDEN=1
fi
if [ "${STREET:-shot}" = shot ]; then
    mkdir -p debug/still
    export STREET=shot FLIX_GE_FRAME_SHOT=debug/still FLIX_GE_HIDDEN=1
fi
exec java -XstartOnFirstThread -Xss32m -Xmx6g --enable-native-access=ALL-UNNAMED -jar artifact/neon.jar
