#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p debug/compare debug/unity
cp Compare.html debug/compare/index.html
for e in "$@"; do
    if [ "$e" = alley ]; then
        STREET=walk ./fge.sh >debug/walk.log 2>&1
        test -s debug/walk/frame-120.png
        cp debug/walk/frame-46.png debug/compare/alley.png
        ffmpeg -loglevel error -framerate 30 -start_number 1 -i debug/walk/frame-%d.png -frames:v 120 -c:v libx264 -threads 6 -crf 15 -pix_fmt yuv420p -movflags +faststart -y debug/compare/alley.mp4
        continue
    fi
    case "$e" in fge|godot|unity) ;; *) exit 2;; esac
    export STREET_RGBA="$PWD/debug/godot.rgba"
    STREET=film "./$e.sh" >"debug/$e-film.log" 2>&1
    case "$e" in
        fge)
            STREET=cars ./fge.sh >debug/cars-film.log 2>&1
            test -s debug/film/frame-120.png
            test -s debug/cars/frame-120.png
            input=(-framerate 30 -start_number 1 -i debug/film/frame-%d.png
                   -framerate 30 -start_number 1 -i debug/cars/frame-%d.png
                   -filter_complex '[0:v][1:v]concat=n=2:v=1:a=0')
            cp debug/film/frame-61.png debug/compare/fge.png
            ;;
        godot)
            test "$(wc -c <"$STREET_RGBA")" -eq "$((1920*1080*4*240))"
            input=(-f rawvideo -pixel_format rgba -video_size 1920x1080 -framerate 30 -i "$STREET_RGBA")
            ffmpeg -loglevel error "${input[@]}" -ss 2 -frames:v 1 -y debug/compare/godot.png
            ;;
        unity)
            test -s debug/unity/frame-240.png
            input=(-framerate 30 -start_number 1 -i debug/unity/frame-%d.png)
            cp debug/unity/frame-61.png debug/compare/unity.png
            ;;
    esac
    ffmpeg -loglevel error "${input[@]}" -frames:v 240 -c:v libx264 -preset fast -threads 6 -crf 15 -pix_fmt yuv420p -g 30 -movflags +faststart -y "debug/compare/$e.mp4"
    ffprobe -v error -select_streams v:0 -show_entries stream=width,height,nb_frames,duration "debug/compare/$e.mp4"
done
