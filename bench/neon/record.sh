#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p debug/compare
cp Compare.html debug/compare/index.html
for e in "$@"; do
    case "$e" in fge|godot|unity) ;; *) exit 2;; esac
    mkdir -p "debug/$e"
    input=(-framerate 60 -start_number 1 -i "debug/$e/frame-%d.png")
    if [ "$e" = godot ]; then
        export STREET_RGBA="$PWD/debug/godot.rgba"
        STREET=film ./godot.sh >debug/godot-film.log 2>&1
        test "$(wc -c <"$STREET_RGBA")" -eq "$((1920*1080*4*240))"
        input=(-f rawvideo -pixel_format rgba -video_size 1920x1080 -framerate 60 -i "$STREET_RGBA")
    else
        STREET=film "./$e.sh" >"debug/$e-film.log" 2>&1
    fi
    if [ "$e" = fge ]; then
        # FGE records after stepping. Start at the unadvanced pose, then resume at tick 128.
        STREET=shot ./fge.sh >debug/still.log 2>&1
        cp debug/still/frame-3.png debug/fge/frame-0.png
        STREET=tail ./fge.sh >debug/tail-film.log 2>&1
        for n in {1..111}; do cp "debug/tail/frame-$n.png" "debug/fge/frame-$((128+n)).png"; done
        input=(-framerate 60 -start_number 0 -i "debug/fge/frame-%d.png")
    fi
    ffmpeg -loglevel error "${input[@]}" -frames:v 240 -c:v libx264 -preset fast -threads 6 -crf 15 -pix_fmt yuv420p -g 30 -movflags +faststart -y "debug/compare/$e.mp4"
    ffmpeg -loglevel error "${input[@]}" -frames:v 1 -y "debug/compare/$e.png"
    echo "$e recorded"
done
