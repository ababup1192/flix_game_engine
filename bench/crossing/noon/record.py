"""Capture the seven-cut FGE sequence at 60 fps, with temporal history before every batch."""
import argparse
from pathlib import Path
import os
import re
from statistics import quantiles
import struct
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'debug/noon-film'
FPS=60
# The supplied screen recording cuts at 0.883, 3.375, 8.175, 10.875,
# 13.775, 17.075 and 20.675 seconds. The following material is a different demo.
CUTS=(0,53,203,491,653,827,1025,1241)


def ramp(a,b,t):
    x=max(0,min(1,(t-a)/(b-a)))
    return x*x*(3-2*x)


def camera(frame):
    """Metres in FGE axes, radians, focus in metres, then f-stop."""
    shot=next(s for s,end in enumerate(CUTS) if frame<end)
    i=frame-CUTS[shot-1]
    t=i/(CUTS[shot]-CUTS[shot-1]-1)
    ease=.65*t+.35*ramp(0,1,t)
    if shot==1:
        lens=(.026,1.348,8.133-.091*t,1.954+.065*t,.02,0,.541,1.644,1.14)
    elif shot==2:
        lens=(1.212-.319*ease,.538+.087*ease,10.568-.367*ease,3.225-.045*ease,
              .048-.052*ease,0,.348,2.481-.38*ease,.7)
    elif shot==3:
        tilt=ramp(.176,1.07,t)
        lens=(.197-.173*ease,1.496+.187*ease,.37+3.732*ease,
              -.13-.31*tilt,-.116-1.268*tilt,-.021-.442*tilt,1.024,7.6,4.4)
    elif shot==4:
        lens=(-.286+.38*ease,1.901-.174*ease,3.162+.764*ease,
              .077-.043*ease,-.109+.021*ease,0,.315,7.89-.76*ease,1.21)
    elif shot==5:
        lens=(-.237+.446*ease,1.238+.079*ease,4.61+2.782*ease,
              .023-.019*ease,-.086+.054*ease,0,.89,5.8,3.9)
    elif shot==6:
        # Pull focus in diopters to avoid a sudden jump in the circle of confusion.
        focus=1/((1-ramp(.48,.87,t))/(3.34-1.25*ease)+ramp(.48,.87,t)/10.42)
        lens=(-.988+1.011*ease,1.119+.23*ease,-1.272+1.31*ease,
              .114-.119*ease,.013-.04*ease,0,.525+.013*ease,focus,.69+.28*t)
    else:
        lens=(.477-.441*ease,1.624-.338*ease,1.209+3.534*ease,
              -.243+.266*ease,-.087+.067*ease,.011-.011*ease,1.012,6.92,2.18)
    return (*lens,shot,i)


def track(file,frames):
    (OUT/file).write_bytes(b''.join(struct.pack('<11f',*camera(f)) for f in frames))


def measure(laps=1):
    # WhyNot: A cold first cut includes pipeline setup. Warm up all three sets
    # and append one tick so the last frame also has an end timestamp.
    warmup=[f for start in (0,CUTS[2],CUTS[5]) for f in range(start,start+40)]
    track('run.bin',warmup+list(range(CUTS[-1]))*laps+[CUTS[-1]-1])
    log=OUT/'run.log'
    with log.open('w') as out:
        subprocess.run(['./fge.sh'],cwd=ROOT,env=dict(os.environ,STREET='noon-run'),
                       stdout=out,stderr=subprocess.STDOUT,timeout=100,check=True)
    data=log.read_text()
    ticks=[(int(i),int(t)) for i,t in re.findall(r'^frame (\d+) (\d+)',data,re.M)]
    if 'Framebuffer size: 1920x1080' not in data or [i for i,_ in ticks]!=list(range(len(warmup)+laps*CUTS[-1]+1)):
        raise ValueError(f'Expected a complete 1920x1080 pass. See {log}')
    times=[t for _,t in ticks[len(warmup):]]
    intervals=[(b-a)*1e-6 for a,b in zip(times,times[1:])]
    if min(intervals)<=0:
        raise ValueError('Non-monotonic frame times')
    for lap in range(laps):
        if laps>1:
            print(f'Lap {lap+1}/{laps}')
        current=intervals[lap*CUTS[-1]:(lap+1)*CUTS[-1]]
        for name,ms in [('all',current)]+[(f'cut {i}',current[a:b]) for i,(a,b) in enumerate(zip(CUTS,CUTS[1:]),1)]:
            p95=quantiles(ms,n=100,method='inclusive')[94]
            p99=quantiles(ms,n=100,method='inclusive')[98]
            print(f'{name:6} {len(ms):4} frames  {1000*len(ms)/sum(ms):5.1f} ticks/s  p95 {p95:.2f} ms  p99 {p99:.2f} ms  max {max(ms):.2f} ms')


def capture(frames):
    assert 0<len(frames)<=128
    track('take.bin',frames)
    last=OUT/f'frame-{len(frames)}.png'
    last.unlink(missing_ok=True)
    with (OUT/'capture.log').open('w') as log:
        subprocess.run(['./fge.sh'],cwd=ROOT,env=dict(os.environ,STREET='noon-film'),
                       stdout=log,stderr=subprocess.STDOUT,timeout=110,check=True)
    if not last.is_file():
        raise RuntimeError('Incomplete FGE capture. See debug/noon-film/capture.log')


def preview():
    keys=[f for a,b in zip(CUTS,CUTS[1:]) for f in (a,(a+b)//2,b-1)]
    capture(keys)
    subprocess.run(['ffmpeg','-loglevel','error','-framerate','60','-start_number','1',
                    '-i','frame-%d.png','-vf','scale=448:-2,tile=3x7','-frames:v','1',
                    '-q:v','2','-y','shots.jpg'],cwd=OUT,check=True)


def record():
    # Pipe each numbered PNG once. Only the current batch occupies scratch space.
    with tempfile.TemporaryDirectory(dir=OUT) as scratch:
        dest=Path(scratch)/'noon.mp4'
        cmd=['ffmpeg','-loglevel','error','-framerate',str(FPS),'-f','image2pipe',
             '-vcodec','png','-i','pipe:0','-threads','6','-c:v','libx264','-preset','fast',
             '-crf','15','-pix_fmt','yuv420p','-movflags','+faststart',
             '-force_key_frames',','.join(str(f/FPS) for f in CUTS[:-1]),str(dest)]
        with subprocess.Popen(cmd,stdin=subprocess.PIPE) as encoder:
            for start in range(0,CUTS[-1],120):
                end=min(start+120,CUTS[-1])
                first=max(0,start-8)
                capture(range(first,end))
                for f in range(start,end):
                    encoder.stdin.write((OUT/f'frame-{f-first+1}.png').read_bytes())
                print(f'{end}/{CUTS[-1]}',flush=True)
            encoder.stdin.close()
            if encoder.wait():
                raise RuntimeError('Video encoder failed')
        subprocess.run(['ffmpeg','-loglevel','error','-ss',str(CUTS[5]/FPS),'-i',str(dest),
                        '-c','copy','-movflags','+faststart','-y',str(OUT/'noon-market.mp4')],check=True)
        dest.replace(OUT/'noon.mp4')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    modes=parser.add_mutually_exclusive_group()
    modes.add_argument('--preview',action='store_true')
    modes.add_argument('--measure',action='store_true',help='Time one full on-screen pass with VSync and no recording')
    modes.add_argument('--measure-twice',action='store_true',help='Time the same sequence twice in one JVM')
    OUT.mkdir(parents=True,exist_ok=True)
    args=parser.parse_args()
    if args.measure or args.measure_twice:
        measure(2 if args.measure_twice else 1)
    elif args.preview:
        preview()
    else:
        record()
