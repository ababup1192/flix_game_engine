#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${OUT:-build/field-film}
mkdir -p "$OUT"
cp="$OUT:build/gl-jar/deps/*:lib/external/*"
while IFS= read -r jar; do cp="$cp:$jar"; done < <(find -L "${FGE_MAVEN_CACHE:-lib/cache}" -name '*desktop-jni*.jar')
javac --release 21 -encoding UTF-8 -cp "$cp" -d "$OUT" bench/field_film/{Film,Measure,Weather,CheckFields}.java
width=${WIDTH:-1280}
fps=${FPS:-60}
seconds=4
if [[ ${STYLE_REEL:-0} == 1 ]]; then seconds=12; fi
n=${FRAMES:-$((fps*seconds))}
flags=(-Djava.awt.headless=true)
if [[ $(uname) == Darwin ]]; then flags+=(-XstartOnFirstThread); fi
if [[ $# == 0 ]]; then set -- lava sky glass meadow sparks; fi
generate() {
    if [[ ${WEATHER:-0} == 1 || ${MEASURE:-0} == 1 || ${CHECK:-0} == 1 ]]; then
        node tools/fields/build.cjs "$OUT/$1" "$1" --weather
    else
        node tools/fields/build.cjs "$OUT/$1" "$1"
    fi
}
if [[ ${CHECK:-0} == 1 ]]; then
    for key in "$@"; do generate "$key"; done
    exec java "${flags[@]}" -cp "$cp" CheckFields "$OUT" "$@"
fi
if [[ ${MEASURE:-0} == 1 ]]; then
    for key in "$@"; do generate "$key"; done
    exec java "${flags[@]}" -cp "$cp" Measure "$OUT" "$width" "${FRAMES:-120}" "$@"
fi
: > "$OUT/list.txt"
for key in "$@"; do
    echo "Rendering $key" >&2
    generate "$key"
    java "${flags[@]}" -cp "$cp" Film "$key" "$OUT/$key" "$width" "$fps" "$n" |
      ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgb24 -s "${width}x$((width*9/16))" -r "$fps" -i - \
        -vf 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p' -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
        -an -c:v libx264 -preset fast -crf 15 -movflags +faststart "$OUT/$key.mp4"
    echo "file '$key.mp4'" >> "$OUT/list.txt"
done
if [[ $# -gt 1 ]]; then
    ffmpeg -loglevel error -y -f concat -safe 0 -i "$OUT/list.txt" -c copy -movflags +faststart "$OUT/Fields.mp4"
fi
