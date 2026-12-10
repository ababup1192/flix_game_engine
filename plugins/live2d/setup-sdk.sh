#!/bin/bash
# Live2D Cubism Core バイナリ配置ヘルパー。
# 公式サイトからダウンロード・展開した Cubism SDK for Native / Web から、
# 必要な Core バイナリだけをゲームの vendor/live2d/ へ配置する（.gitignore 対象）。
#
# 使い方:
#   plugins/live2d/setup-sdk.sh <ゲームフォルダ> [--native <SDK展開先>] [--web <SDK展開先>] [--symlink]
#
# 例:
#   plugins/live2d/setup-sdk.sh plugins/live2d/demo
#   plugins/live2d/setup-sdk.sh my_game --native ~/live2d-sdk/CubismSdkForNative-5-r.5 --web ~/live2d-sdk/CubismSdkForWeb-5-r.5
set -euo pipefail

if [ $# -lt 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  cat <<'EOF'
使い方: plugins/live2d/setup-sdk.sh <ゲームフォルダ> [--native <dir>] [--web <dir>] [--symlink]

Live2D Cubism SDK はプロプライエタリなため、エンジンからは配布していません。
以下の公式ページからダウンロード・展開したフォルダを指定（または ~/live2d-sdk か ~/Downloads へ配置）してください:
  - Desktop (Native): https://www.live2d.com/sdk/download/native/
  - Web:              https://www.live2d.com/sdk/download/web/
EOF
  exit 0
fi

GAME_DIR="$1"
shift
NATIVE_DIR=""
WEB_DIR=""
USE_SYMLINK=0

while [ $# -gt 0 ]; do
  case "$1" in
    --native)  NATIVE_DIR="${2:-}"; shift 2 ;;
    --web)     WEB_DIR="${2:-}"; shift 2 ;;
    --symlink) USE_SYMLINK=1; shift ;;
    *) echo "[live2d-setup] 不明な引数: $1" >&2; exit 2 ;;
  esac
done

find_first() {
  for pat in "$@"; do
    for d in $pat; do
      if [ -d "$d" ]; then
        echo "$d"
        return 0
      fi
    done
  done
  return 1
}

if [ -z "$NATIVE_DIR" ]; then
  NATIVE_DIR=$(find_first "$HOME/live2d-sdk/CubismSdkForNative-*" "$HOME/Downloads/CubismSdkForNative-*" || true)
fi
if [ -z "$WEB_DIR" ]; then
  WEB_DIR=$(find_first "$HOME/live2d-sdk/CubismSdkForWeb-*" "$HOME/Downloads/CubismSdkForWeb-*" || true)
fi

place_file() {
  local src="$1"
  local dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [ "$USE_SYMLINK" -eq 1 ]; then
    ln -sfn "$src" "$dst"
    echo "  link: $dst -> $src"
  else
    cp "$src" "$dst"
    echo "  copy: $dst"
  fi
}

MISSING=0

# Desktop Core
if [ -n "$NATIVE_DIR" ] && [ -d "$NATIVE_DIR/Core" ]; then
  echo "[live2d-setup] Native SDK: $NATIVE_DIR"
  MAC_LIB="$NATIVE_DIR/Core/dll/macos/libLive2DCubismCore.dylib"
  WIN_LIB="$NATIVE_DIR/Core/dll/windows/x86_64/Live2DCubismCore.dll"
  LIN_LIB="$NATIVE_DIR/Core/dll/linux/x86_64/libLive2DCubismCore.so"
  [ -f "$MAC_LIB" ] && place_file "$MAC_LIB" "$GAME_DIR/vendor/live2d/native/libLive2DCubismCore.dylib"
  [ -f "$WIN_LIB" ] && place_file "$WIN_LIB" "$GAME_DIR/vendor/live2d/native/Live2DCubismCore.dll"
  [ -f "$LIN_LIB" ] && place_file "$LIN_LIB" "$GAME_DIR/vendor/live2d/native/libLive2DCubismCore.so"
else
  echo "[live2d-setup] Native SDK が見つかりません（Desktop 実行に必要）"
  echo "  ダウンロード: https://www.live2d.com/sdk/download/native/"
  MISSING=1
fi

# Web Core
if [ -n "$WEB_DIR" ] && [ -f "$WEB_DIR/Core/live2dcubismcore.min.js" ]; then
  echo "[live2d-setup] Web SDK: $WEB_DIR"
  place_file "$WEB_DIR/Core/live2dcubismcore.min.js" "$GAME_DIR/vendor/live2d/web/live2dcubismcore.min.js"
else
  echo "[live2d-setup] Web SDK が見つかりません（Web 書き出しに必要）"
  echo "  ダウンロード: https://www.live2d.com/sdk/download/web/"
  MISSING=1
fi

if [ "$MISSING" -eq 1 ]; then
  echo ""
  echo "展開したフォルダを ~/live2d-sdk/ または --native / --web で渡して再実行してください。"
  exit 1
fi

echo "[live2d-setup] 配置完了: $GAME_DIR/vendor/live2d/"
