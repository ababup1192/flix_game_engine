#!/bin/bash
set -eu
cd "$(dirname "$0")"
set --
if [ "${STREET:-}" != run ] && [ "${STREET:-}" != stroll ]; then set -- --disable-render-loop; fi
exec "${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}" --path godot --rendering-method forward_plus --rendering-driver metal --resolution 1920x1080 "$@"
