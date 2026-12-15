#!/bin/bash
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$1
python3 "$here/report.py" "$out" > "$out/results.txt"
python3 "$here/score.py" "$out/sound.wav"
codec=(-c:v libx264 -threads 5 -preset veryfast -crf 18 -pix_fmt yuv420p -movflags +faststart -c:a aac -b:a 192k)
ffmpeg -v error -y -f rawvideo -pixel_format rgba -video_size 1920x1080 -framerate 30 -i "$out/siege2.rgba" -i "$out/sound.wav" \
  -filter_complex_script "$out/hud.txt" -map '[clean]' -map 1:a "${codec[@]}" "$out/Siege-Frontline.mp4" \
  -map '[bench]' -map 1:a "${codec[@]}" "$out/Siege-Frontline-Bench.mp4"
