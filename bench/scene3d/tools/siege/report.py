"""Summarize Siege.measure in camera order and make a per-second overlay."""
import math
import statistics
import sys
from pathlib import Path

root = Path(sys.argv[1])
raw = (root / "measure.log").read_text().splitlines()
assert "ERRORS 0" in raw
rows = [line.split()[1:] for line in raw if line.startswith("ROW ")]
assert len(rows) == 4*732
data = {"true": [], "false": []}
for j, flag in enumerate(("true","false","false","true")):
    seq = rows[j*732+12:(j+1)*732]
    assert all(row[0] == flag and abs(float(row[1])-i/30)<.001 for i,row in enumerate(seq))
    data[flag].append([tuple(map(int,r[2:])) for r in seq])


def metrics(flag, lo, hi):
    values = [row for seq in data[flag] for row in seq[lo:hi]]
    ms = [r[0]/1e6 for r in values]
    return (1000/statistics.mean(ms), sorted(ms)[math.ceil(len(ms)*.95)-1],
            statistics.median(r[2] for r in values)/1e6, 100*statistics.mean(t>1000/60 for t in ms),
            max(ms), max(r[3] for r in values), max(r[4] for r in values))


cuts = [0,120,197,278,365,458,563,720]
names = ["空撮","突撃","魔法陣","一斉着弾","オーク接近","城壁崩壊","突破"]
print("scene off_fps on_fps p95_ms gpu_median_ms over16.67_pct max_ms objects calls")
for name, lo, hi in [("全体",0,720)]+list(zip(names,cuts,cuts[1:])):
    print(name,round(metrics("false",lo,hi)[0],1),*(round(x,1) for x in metrics("true",lo,hi)))
for k in data:
    print(k, [round(1e9/statistics.mean(x[0] for x in seq),1) for seq in data[k]])
    print("1s", [round(metrics(k,i,i+30)[0],1) for i in range(0,720,30)])

print("fraction over 8.33ms", sum(x[0]>1e9/120 for seq in data["true"] for x in seq)/1440)
import csv
with (root/"siege.csv").open("w", newline="") as out:
    writer = csv.writer(out)
    writer.writerow(["effects","run","time_s","elapsed_ns","submit_ns","gpu_sample_ns","instances","draw_calls","mesh_uploads","volumes"])
    for mode, runs in data.items():
        for run,values in enumerate(runs):
            for i,r in enumerate(values):
                writer.writerow([mode,run+1,round(i/30,5),*r])
filters = ["vflip","format=yuv420p","split=2[clean][stats];[stats]drawbox=x=40:y=38:w=442:h=159:color=0x080f1d@0.86:t=fill",
           "drawbox=x=40:y=38:w=5:h=159:color=0xf3be68:t=fill"]
def title(text,x,y,size,color,first=0,last=719):
    filters.append(f"drawtext=fontfile='/System/Library/Fonts/ヒラギノ角ゴシック W5.ttc':text='{text}':fontsize={size}:fontcolor={color}:x={x}:y={y}:enable='between(n,{first},{last})'")
title("FGE   /   WebGPU     1920 × 1080",67,57,21,"0xf3be68")
title("別計測・各1秒区間の平均   /   VFX ON",67,156,20,"0xc0d5df")
for sec in range(24):
    fps=metrics("true",sec*30,sec*30+30)[0]
    title(f"{fps:.1f} fps",66,91,48,"white",sec*30,sec*30+29)
for name,lo,hi in zip(names,cuts,cuts[1:]):
    title(name,329,103,26,"0x88ecde",lo,hi-1)
(root/"hud.txt").write_text("[0:v]"+",".join(filters)+"[bench]")
