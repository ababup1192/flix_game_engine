"""Offline stereo score and sound effects. No samples or external packages."""
from math import exp, pi, sin, tanh
from random import Random
from array import array
import sys
import wave

sr = 24000
frames = sr*84
rng = Random(108)
track = [array("f",[0])*frames for _ in range(2)]
def voice(t,dur,frequency,gain,attack,decay,pan=0,slide=0,noise=0,brightness=.25):
    start = round(t*sr)
    phase = 0.0
    low = 0.0
    for i in range(min(int(dur*sr),frames-start)):
        x = i/sr
        phase += (frequency+slide*exp(-5*x/dur))*2*pi/sr
        env = min(1,x/attack)*exp(-decay*x/dur)*min(1,10*(1-x/dur))
        low += min(1,frequency/sr*3)*(rng.uniform(-1,1)-low) if noise else 0
        s = gain*env*((1-noise)*(sin(phase)+brightness*sin(2*phase)+.15*sin(3*phase))+noise*low*3)
        track[0][start+i] += s*(1-pan)
        track[1][start+i] += s*(1+pan)

def drum(t,g):
    voice(t,1.45,48,g,.004,6,slide=84)
    voice(t,.38,880,g*.61,.002,7,noise=1)
    voice(t,1.15,150,g*.54,.009,3.8,noise=.94)

# Brass fifths, low strings, drum ostinato
for n,hz in enumerate([73.42,58.27,65.41,87.31,73.42,49,58.27,65.41,73.42,73.42,58.27,73.42]*3+[49,58.27,65.41,55,73.42,73.42]):
    t=2*n
    for j,ratio in enumerate([.5,1,1.5,2.005]):
        voice(t,2.65,ratio*hz,.116 if j<2 else .065,.2,1.08,(j-1.5)*.26,slide=-1.1,brightness=.49)
    for j in range(4):
        beat=t+j*.5
        if 24.5<beat<26.5 or 51<beat<54 or beat>81: continue
        drum(beat,.36 if j==0 else .18)
        voice(beat,.45,hz*2,.061,.022,3.2,brightness=.7)
        if j%2: drum(beat+.253,.11)
for t,fr in [(0,146.83),(2,174.61),(3,196),(4,220),(6,261.63),(8,293.66),(10,220),(12,116.54),(14,130.81),(16.3,146.83),(19,220),(20,233.08),(22,293.66)]:
    voice(t,2.28,fr,.085,.17,2.1,pan=-.27,slide=-2.4,brightness=.61)
    voice(t+.015,2.24,fr*.997,.071,.13,2.4,pan=.34,brightness=.7)
for start, melody in [(26,[146.83,220,196,174.61,130.81,146.83]),
                      (40,[116.54,130.81,146.83,174.61,220,196]),
                      (54,[293.66,261.63,220,196,220,174.61]),
                      (68,[146.83,174.61,196,233.08,261.63,220,293.66])]:
    for j,fr in enumerate(melody):
        for side in [-1,1]:
            voice(start+2*j,2.46,fr*(1+.003*side),.085,.19,1.6,pan=.3*side,slide=-3,brightness=.55)
for j in range(720):
    t=2.2+80*rng.random()
    voice(t,.19,1300+rng.random()*2400,.046,.002,5,rng.uniform(-.9,.9),noise=.84)
for k in range(20):
    t=4.6+4*k
    for j,fr in enumerate([587.3,880,1174.7,1760]):
        voice(t-1.85+j*.093,1.7,fr,.041,.022,3.4,pan=.37*(-1)**j,slide=-16,brightness=.14)
    voice(t-1.36,1.57,270,.15,.56,1,slide=1600,noise=.97)
    drum(t,.48)
    voice(t,1.35,98,.33,.018,3.3,slide=650,noise=.98)
    if k%4==1:
        for j in range(8):
            voice(t+j*.074,.18,2200,.21,.001,5,pan=.42*(-1)**j,noise=1)
    elif k%4==2:
        for j in range(12):
            voice(t+j*.055,1.1,1174.7*(1+j%4/2),.041,.002,5,pan=rng.uniform(-.8,.8))
    elif k%4==3:
        for j in range(4):
            drum(t+.15*j,.34)
for t in [2.5,26.28,26.51,26.87,27.2]:
    drum(t,.76 if t==26.28 else .42)
for j in range(135):
    t=26.28+rng.random()**2*2.48
    voice(t,.36,160+rng.random()*1000,.126,.002,4.2,rng.uniform(-1,1),slide=360,noise=.88)
# Use the same contact events as the rendered picture, including interruptions.
from pathlib import Path
events = [line.split() for line in (Path(sys.argv[1]).parent/"film.log").read_text().splitlines() if line.startswith("ROW ")]
if len(events)!=2520:
    raise ValueError("Incomplete film")
previous=0
for i,row in enumerate(events):
    t=i/30
    total=int(row[11])
    if total>previous and i%7==0:
        voice(t,.151,1480+rng.random()*892,.041,.001,4,rng.uniform(-.9,.9),noise=.42)
    previous=total
    if float(row[-1])>=0 and float(row[-2])==0:
        j=i%5
        side=.26*(-1)**i
        for ch in track:
            for i in range(int((t-.21)*sr),int((t+.29)*sr)):
                ch[i]*=1-.32*min(1,(i/sr-t+.21)*10,(t+.29-i/sr)*7)
        voice(t-.204,.217,1260,.18,.15,1.1,side,slide=-1050,noise=.99)
        voice(t,.115,4030,.245,.001,5,side,noise=.91)
        voice(t,.33,138,.27,.001,5,slide=147)
        for p,fr in enumerate((1291,1967,3274,4683)):
            voice(t,.68,fr*(1+.045*j),.086/(1+p*.32),.001,5,-side,slide=13,brightness=.11)
for j in range(14):
    t=3.74+j*6
    for i in range(14):
        pan=rng.uniform(-.8,.8)
        dt=rng.uniform(0,.39)
        voice(t+dt,.089,242,.103,.001,4,pan,slide=660)
        voice(t+dt,.59,1760,.059,.033,3,-pan,slide=1334,noise=.96)
        voice(t+dt+1.43,.134,124,.121,.003,5,pan,slide=574,noise=.65)
out = array('h')
for i in range(frames):
    for ch in range(2):
        delay = 3731+ch*534
        if i>delay:
            track[ch][i]+=track[1-ch][i-delay]*.24
        out.append(int(27500*tanh(track[ch][i]*1.35)*min(1,(frames-i)/sr)))
with wave.open(sys.argv[1],"wb") as w:
    w.setparams((2,2,sr,0,"NONE","NONE"))
    w.writeframes(out.tobytes())
