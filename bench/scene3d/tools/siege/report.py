"""Summarize one run or a paired comparison and generate the film overlay."""
import csv
from pathlib import Path
from statistics import mean, median
import sys

root = Path(sys.argv[1])
takes = sys.argv[2:] or ["measure"]
data = {}
wall = {}
for take in takes:
    log = (root/(take+".log")).read_text().splitlines()
    if "ERRORS 0" not in log:
        raise ValueError(f"Incomplete run {take}")
    rows = []
    for line in log:
        if line.startswith("WALL "):
            wall[take] = int(line.split()[1])
        if line.startswith("ROW "):
            _, flag, t, *values = line.split()
            if flag!="true" or abs(float(t)*30-len(rows))>.001 or len(values)!=18:
                raise ValueError(f"Bad row {line}")
            rows.append(tuple(map(int, values[:-2]))+tuple(map(float,values[-2:])))
    if len(rows)!=2520:
        raise ValueError(f"Bad frame count {take}")
    if data and any(a[8:14]+a[15:] != b[8:14]+b[15:] for a,b in zip(rows,next(iter(data.values())))):
        raise ValueError("Simulation diverged")
    data[take] = rows

def fps(rows):
    return 1e9/mean(row[0] for row in rows)

print("FGE Siege Frontline | 1920x1080 Dawn offscreen | one 30Hz simulation step per frame")
print("Includes cold frames. Excludes readback, audio and encoding.")
with (root/"siege.csv").open("w", newline="") as out:
    writer = csv.writer(out)
    writer.writerow("take time_s elapsed_ns submit_ns gpu_sample_ns instances draw_calls mesh_uploads volumes simulation_ns melee_total launches_total airborne spell_total giant_total charge_total assembly_ns pairs contact_age_s camera_subject".split())
    for mode, rows in data.items():
        for i,r in enumerate(rows):
            writer.writerow([mode,round(i/30,5),*r])
        times = sorted(r[0]/1e6 for r in rows)
        gpu = [r[2]/1e6 for r in rows if r[2]>0]
        print(f"{mode}  {fps(rows):.2f} fps  median {median(times):.2f} ms  p95 {times[2393]:.2f} ms")
        print(f"Simulation median {median(r[7] for r in rows)/1e6:.2f} ms  scene assembly median {median(r[14] for r in rows)/1e6:.3f} ms  GPU median {median(gpu) if gpu else 0:.2f} ms")
        if mode in wall:
            print(f"Wall including final GPU readback and logging {wall[mode]/1e9:.3f} s  {len(rows)*1e9/wall[mode]:.2f} fps")
        for hz in (60,120):
            print(f"Frames within {hz} fps budget  {sum(t<=1000/hz for t in times)/len(times):.1%}")
        seconds = [fps(rows[i:i+30]) for i in range(0,len(rows),30)]
        print(f"1s minimum {min(seconds):.1f} at {seconds.index(min(seconds))}s, maximum {max(seconds):.1f}, below 60 fps {sum(f<60 for f in seconds)}/84, below 120 fps {sum(f<120 for f in seconds)}/84")

rows = next(iter(data.values()))
print("Peak concurrent pairs",max(r[15] for r in rows),"contacts",rows[-1][8],"tracked contacts",sum(r[16]==0 and r[17]>=0 for r in rows))
print("Peak airborne",max(r[10] for r in rows),"total launches",rows[-1][9],"spells / giants / charges",*rows[-1][11:14])
filters = ["vflip","format=yuv420p","split=2[clean][stats];[stats]drawbox=x=40:y=38:w=472:h=159:color=0x080f1d@0.86:t=fill",
           "drawbox=x=40:y=38:w=5:h=159:color=0xf3be68:t=fill"]
def title(text,x,y,size,color,first=0,last=2519):
    filters.append(f"drawtext=fontfile='/System/Library/Fonts/ヒラギノ角ゴシック W5.ttc':text='{text}':fontsize={size}:fontcolor={color}:x={x}:y={y}:enable='between(n,{first},{last})'")

title("FGE    /    8,192 AGENTS    +    VFX",67,57,21,"0xf3be68")
title("フルHD・別計測の区間平均   /   30フレーム",67,156,19,"0xc0d5df")
for i in range(0,len(rows),30):
    shot = rows[i:i+30]
    title(f"{fps(shot):.1f} fps",66,91,46,"white",i,i+29)
    title(f"交戦中   {round(mean(r[15] for r in shot))} 組",315,107,20,"0x88ecde",i,i+29)
(root/"hud.txt").write_text("[0:v]"+",".join(filters)+"[bench]")
