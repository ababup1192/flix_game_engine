"""Offline stereo score and sound effects. No samples or external packages."""
from math import exp, pi, sin, tanh
from random import Random
from array import array
import sys
import wave

sr = 24000
frames = sr*24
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
for n,hz in enumerate([73.42,58.27,65.41,87.31,73.42,49,58.27,65.41,73.42,73.42,58.27,73.42]):
    t=2*n
    for j,ratio in enumerate([.5,1,1.5,2.005]):
        voice(t,2.65,ratio*hz,.116 if j<2 else .065,.2,1.08,(j-1.5)*.26,slide=-1.1,brightness=.49)
    for j in range(4):
        beat=t+j*.5
        if 15.2<beat<16.4: continue
        drum(beat,.36 if j==0 else .18)
        voice(beat,.45,hz*2,.061,.022,3.2,brightness=.7)
        if j%2: drum(beat+.253,.11)
for t,fr in [(0,146.83),(2,174.61),(3,196),(4,220),(6,261.63),(8,293.66),(10,220),(12,116.54),(14,130.81),(16.3,146.83),(19,220),(20,233.08),(22,293.66)]:
    voice(t,2.28,fr,.085,.17,2.1,pan=-.27,slide=-2.4,brightness=.61)
    voice(t+.015,2.24,fr*.997,.071,.13,2.4,pan=.34,brightness=.7)
for j in range(160):
    t=3.92+2.72*rng.random()
    voice(t,.13,1300+rng.random()*2400,.048,.002,5,rng.uniform(-.9,.9),noise=.84)
for t in [6.54,7.44,8,10.06,12.18]:
    for j,fr in enumerate([587.3,880,1174.7,1760]):
        voice(t+j*.093,1.7,fr,.041,.022,3.4,pan=.37*(-1)**j,slide=-16,brightness=.14)
    voice(t,1.57,270,.15,.56,1,slide=1600,noise=.97)
for t in [9.68,10.03,10.32,12.34,12.7,14.12,15.05,16.29,16.51,16.87,17.2,18.86,20.2]:
    drum(t,.76 if t==16.29 else .42)
    voice(t,1.35,98,.33,.018,3.3,slide=650,noise=.98)
for j in range(135):
    t=16.28+rng.random()**2*2.48
    voice(t,.36,160+rng.random()*1000,.126,.002,4.2,rng.uniform(-1,1),slide=360,noise=.88)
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
