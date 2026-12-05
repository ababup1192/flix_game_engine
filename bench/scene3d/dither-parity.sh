#!/usr/bin/env bash
# dither-parity.sh — 描き手ごとに「物 1 体 ＝ withDitherOpacity(1-f) の体 ＋ withDitherComplement(1-f) の体」の絵が画素まで同じかを見る（自分自身との比べ）。
#
#   bench/scene3d/dither-parity.sh [pc|web|all]   既定 all（どこから流してもよい・engine の根へ移って流す）
#
# pc  = bin/gl-capture.sh で bench/scene3d の field を GL と WebGPU（Dawn）で撮り、DITHER=0 と DITHER=<f の %> の 3 コマ目の SHA を比べる
# web = make bench-web-export で書き出した bench/scene3d を web-capture で WebGPU と WebGL2 で撮り、dither=0 と dither=<f の %> の SHA を比べる
# 場面は不透明（opaque・f = 25・50・75 %）と太陽の影（shadow・f = 50 %）。補い合えば各画素はちょうど 1 体が描くので、違えば式か丸めの抜け。
# 違えば exit 1。撮った物は build/dither-parity/ に残す。
set -euo pipefail
engine=$(cd "$(dirname "$0")/../.." && pwd)
cd "$engine"
which=${1:-all}
out="$engine/build/dither-parity"
rm -rf "$out"
mkdir -p "$out"
cases=("opaque25||25" "opaque50||50" "opaque75||75" "shadow50|SHADOW=1|50")
fail=0

# WhyNot: 物の数を crowd の 1 万にしない — 比べるのは絵の一致だけで、撮る時間を短く保つ（400 体で全部が画面に入る）。
knobs_of() { echo "SCENE=field COUNT=400 MATS=1 SHAPES=1 MOVING=100 ALPHA=0 $1"; }

compare() { # $1 = 名前  $2 = DITHER=0 の絵  $3 = DITHER=f の絵
	local a b
	a=$(shasum -a 256 "$2" | cut -d' ' -f1)
	b=$(shasum -a 256 "$3" | cut -d' ' -f1)
	if [ "$a" = "$b" ]; then echo "[dither-parity] 一致: $1"; else echo "[dither-parity] 違う: $1（$2 と $3）" >&2; fail=1; fi
}

if [ "$which" = pc ] || [ "$which" = all ]; then
	for backend in gl webgpu; do
		for c in "${cases[@]}"; do
			IFS='|' read -r name extra pct <<< "$c"
			for d in 0 "$pct"; do
				dir="$out/pc-$backend-$name-dither$d"
				env $(knobs_of "$extra") DITHER=$d FRAMES=3 bin/gl-capture.sh --backend "$backend" "$dir" "bench/scene3d:" > "$dir.log" 2>&1 || { echo "[dither-parity] 撮れなかった: $dir.log" >&2; exit 1; }
			done
			compare "pc $backend $name" "$out/pc-$backend-$name-dither0/scene3d/frame-3.png" "$out/pc-$backend-$name-dither$pct/scene3d/frame-3.png"
		done
	done
fi

if [ "$which" = web ] || [ "$which" = all ]; then
	make --no-print-directory bench-web-export BENCH=scene3d > "$out/web-export.log" 2>&1 || { echo "[dither-parity] 書き出せなかった: $out/web-export.log" >&2; exit 1; }
	for backend in webgpu webgl2; do
		for c in "${cases[@]}"; do
			IFS='|' read -r name extra pct <<< "$c"
			query="scene=field&n=400&mats=1&shapes=1&moving=100&alpha=0"
			[ -n "$extra" ] && query="$query&$(echo "$extra" | tr 'A-Z' 'a-z')"
			dev="capture:30"; [ "$backend" = webgl2 ] && dev="capture:30,webgl2"
			for d in 0 "$pct"; do
				bin/fge web-capture "index.html?$query&dither=$d" "$out/web-$backend-$name-dither$d.png" --dir build/bench-web/scene3d --dev "$dev" --size 960x540 --wait 120 \
					> "$out/web-$backend-$name-dither$d.log" 2>&1 || { echo "[dither-parity] 撮れなかった: $out/web-$backend-$name-dither$d.log" >&2; exit 1; }
			done
			compare "web $backend $name" "$out/web-$backend-$name-dither0.png" "$out/web-$backend-$name-dither$pct.png"
		done
	done
fi
exit $fail
