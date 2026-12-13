#!/bin/bash
set -eu
cd "$(dirname "$0")"
export STREET_ROOT="$PWD"
if [ "${1:-}" = build ]; then
  editor=${UNITY:-/Applications/Unity/Hub/Editor/6000.6.12f1/Unity.app/Contents/MacOS/Unity}
  exec "$editor" -batchmode -nographics -quit -projectPath "$PWD/unity" -buildTarget OSXUniversal -executeMethod BuildStreet.Run -logFile "$PWD/debug/editor.log"
fi
set --
if [ "${STREET:-}" != run ] && [ "${STREET:-}" != stroll ]; then set -- -batchmode; fi
exec unity/Out/Crossing.app/Contents/MacOS/Crossing "$@" -force-metal -screen-width 1920 -screen-height 1080 -screen-fullscreen 0 -logFile -
