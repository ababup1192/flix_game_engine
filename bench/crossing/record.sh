#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p debug/compare
cp Compare.html debug/compare/index.html
cp Compare.html debug/compare/alley.html
for name in "$@"; do
    case "$name" in
        alley) engine=fge; mode=walk ;;
        godot-alley|unity-alley) engine=${name%-alley}; mode=walk ;;
        fge|godot|unity) engine=$name; mode=film ;;
        *) exit 2 ;;
    esac
    count=240
    still=60
    if [ "$mode" = walk ]; then count=120; still=45; fi
    export STREET_RGBA="$PWD/debug/$name.rgba"
    mkdir -p "debug/$name"
    STREET=$mode "./$engine.sh" >"debug/$name-film.log" 2>&1
    if grep -E '^(SCRIPT ERROR|ERROR|Exception|[[:alnum:].]+Exception:)' "debug/$name-film.log"; then exit 1; fi
    case "$engine" in
        fge)
            test -s "debug/$mode/frame-120.png"
            input=(-framerate 30 -start_number 1 -i "debug/$mode/frame-%d.png")
            if [ "$mode" = film ]; then
                STREET=cars ./fge.sh >debug/cars-film.log 2>&1
                test -s debug/cars/frame-120.png
                input+=(-framerate 30 -start_number 1 -i debug/cars/frame-%d.png
                         -filter_complex '[0:v][1:v]concat=n=2:v=1:a=0')
            fi
            cp "debug/$mode/frame-$((still+1)).png" "debug/compare/$name.png"
            ;;
        godot)
            test "$(wc -c <"$STREET_RGBA")" -eq "$((1920*1080*4*count))"
            input=(-f rawvideo -pixel_format rgba -video_size 1920x1080 -framerate 30 -i "$STREET_RGBA")
            ffmpeg -loglevel error "${input[@]}" -vf "select=eq(n\,$still)" -frames:v 1 -y "debug/compare/$name.png"
            ;;
        unity)
            test -s "debug/$name/frame-$count.png"
            input=(-framerate 30 -start_number 1 -i "debug/$name/frame-%d.png")
            cp "debug/$name/frame-$((still+1)).png" "debug/compare/$name.png"
            ;;
    esac
    ffmpeg -loglevel error "${input[@]}" -frames:v "$count" -c:v libx264 -preset fast -threads 6 -crf 15 -pix_fmt yuv420p -g 30 -movflags +faststart -y "debug/compare/$name.mp4"
    ffprobe -v error -select_streams v:0 -show_entries stream=width,height,nb_frames,duration "debug/compare/$name.mp4"
done
