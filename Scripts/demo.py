#!/usr/bin/env python3
"""Generate the two original Keyfall études. No audio or external MIDI assets."""
import struct
from pathlib import Path
from math import sin
OUT = Path(__file__).resolve().parents[1] / 'Resources'
DIV = 480

def vlq(n):
    v=[n&127]
    while n>127:
        n >>= 7
        v.append((n&127)|128)
    return bytes(reversed(v))

def meta(kind,data):
    return bytes([255,kind])+vlq(len(data))+data

class Track:
    def __init__(self,title,ch=None,program=0):
        self.events=[]
        self.ch=ch
        self.add(0,meta(3,title.encode('utf-8')),0)
        if ch is not None: self.add(0,bytes([0xc0+ch,program]),1)
    def add(self,time,data,order=2):
        self.events.append((round(time*DIV),order,data))
    def cc(self,t,code,value):
        self.add(t,bytes([0xb0+self.ch,code,value]),2)
    def tempo(self,t,bpm):
        self.add(t,meta(81,round(60_000_000/bpm).to_bytes(3,'big')))
    def note(self,t,key,length,velocity):
        self.add(t,bytes([0x90+self.ch,key,round(velocity)]),4)
        self.add(t+length,bytes([0x80+self.ch,key,0]),3)
    def data(self):
        buf=bytearray()
        last=0
        for t,_,data in sorted(self.events):
            buf+=vlq(t-last)+data
            last=t
        buf+=b'\0\xff\x2f\0'
        return b'MTrk'+struct.pack('>I',len(buf))+buf

def write(file,tracks):
    data=b'MThd'+struct.pack('>IHHH',6,1,len(tracks),DIV)+b''.join(tr.data() for tr in tracks)
    (OUT/file).write_bytes(data)

def piano():
    conductor=Track('微光练习曲')
    conductor.add(0,meta(88,bytes([4,2,24,8])))
    for t,b in [(0,104),(32,108),(64,99),(80,105),(96,110),(120,97),(124,86),(126,70)]:
        conductor.tempo(t,b)
    right=Track('右手 · 旋律',0)
    left=Track('左手 · 伴奏',1)
    # Root, fifth, octave, chord colour and upper neighbour.
    harmony=[(38,45,50,54,57),(37,45,49,52,57),(35,42,47,50,54),(30,37,42,45,49),
             (31,38,43,47,50),(30,38,42,45,50),(28,35,40,43,47),(33,40,45,49,52)]
    tune=[
        [(69,1),(74,.5),(76,.5),(78,1.5),(81,.5)],
        [(76,.75),(73,.25),(69,1),(64,.5),(69,.5),(73,1)],
        [(74,1.5),(69,.5),(66,.5),(69,.5),(71,1)],
        [(73,1),(69,.5),(66,.5),(64,1.5),(66,.5)],
        [(67,.75),(69,.25),(71,1),(74,.5),(78,.5),(79,1)],
        [(78,1.5),(74,.5),(69,1),(66,.5),(64,.5)],
        [(67,.5),(71,.5),(76,1.5),(78,.5),(76,.5),(74,.5)],
        [(73,1),(71,.5),(69,.5),(76,1.5),(73,.5)]]
    for bar in range(32):
        t=bar*4
        phase=bar//8
        j=bar%8
        h=harmony[j]
        if bar==30: h=harmony[7]
        if bar==31: h=harmony[0]
        if bar==31:
            for pitch in [26,38,45,50]:left.note(t,pitch,3.8,53)
            for i,pitch in enumerate([62,66,69,76,81,86]):right.note(t+i*.12,pitch,3.8-i*.12,68-i*3)
            break
        for track in [left,right]:
            track.cc(t+.02,64,96)
            track.cc(t+3.89,64,0)
        dynamic=6*sin(bar*.7)+[0,6,-6,4][phase]
        pattern=[[0,1,2,3,4,3,2,1],[0,2,1,3,4,2,3,1],[0,1,3,2,4,3,2,1]][j%3]
        if phase==2: pattern=[0,1,3,2]
        for k,pos in enumerate(pattern):
            step=4/len(pattern)
            left.note(t+k*step,h[pos],(1.38 if k==0 else .86)*step, [73,56,61,55,67,52,58,50][k]+dynamic)
        if (j%2==0 and phase!=2) or phase==3: left.note(t,h[0]-12,1.7,63+dynamic)
        phrase=tune[j]
        if phase==1:phrase=tune[(j+4)%8]
        if phase==2:
            phrase=[(h[3]+12,1.5),(h[4]+12,.5),(h[2]+12,1),(h[1]+24,1)]
        if bar==30:phrase=[(76,1),(73,1),(71,.5),(69,.5),(73,1)]
        at=t
        for k,(key,length) in enumerate(phrase):
            key+=12 if (phase==1 and k in [1,2]) or (phase==3 and k==0) else 0
            v=82+dynamic+4*sin(1.7*k+j)
            right.note(at,key,max(.11,length-.055),v)
            if k==0 or (phase in [1,3] and length>=.9) or (bar==0 and k==3):
                candidates=[n+o for n in h[1:] for o in (12,24) if key-14<=n+o<=key-3 and n+o>=55]
                if candidates:
                    right.note(at,max(candidates),max(.15,length-.10),v-17)
                    if len(candidates)>2 and phase!=2: right.note(at,min(candidates),max(.12,length-.13),v-23)
            at+=length
    write('Glimmer.mid',[conductor,right,left])

def ensemble():
    c=Track('林间小夜曲')
    c.add(0,meta(88,bytes([4,2,24,8])))
    c.tempo(0,92)
    c.tempo(60,84)
    flute=Track('长笛',0,73)
    guitar=Track('尼龙弦吉他',1,24)
    strings=Track('弦乐',2,48)
    bass=Track('贝斯',3,33)
    kit=Track('鼓组',9,0)
    for t,v,p in [(flute,113,72),(guitar,95,48),(strings,68,80),(bass,86,62),(kit,94,64)]:
        t.cc(0,7,v)
        t.cc(0,10,p)
    chords=[(36,55,59,64,67),(33,52,57,60,64),(29,53,57,60,64),(31,50,55,59,62)]
    for i in range(16):
        t=i*4
        h=chords[i%4 if i!=15 else 0]
        if i==15:
            for p in h[1:]: guitar.note(t,p,3,79)
            flute.note(t,72,3.6,92)
            strings.note(t,60,3.6,65)
            bass.note(t,36,3.4,77)
            break
        for n,k in enumerate([0,2,1,3,4,3,2,1]):guitar.note(t+n*.5,h[k]+(12 if k==0 else 0),.9,69+7*(n%2))
        for n in [0,1,2.5,3.5]:bass.note(t+n,h[0]+(7 if n==2.5 else 0),.38 if n!=0 else .75,79)
        for k in (1,2,3):strings.note(t,h[k],3.82,61)
        phrase=[[76,74,72,71,67],[69,72,76,79,81],[79,76,72,69,72],[74,71,67,69,71]][i%4]
        if (i//4)%2: phrase=list(reversed(phrase))
        at=t
        for key,d in zip(phrase,[1,.5,.5,.75,1.25]):
            flute.note(at,key,d-.06,86+i%4*2)
            at+=d
        for n in range(8):
            kit.note(t+n*.5,42,.12,49 if n%2 else 68)
            if n in [0,3,4]:kit.note(t+n*.5,36,.2,94)
            if n in [2,6]:kit.note(t+n*.5,38,.18,81)
    write('Nocturne.mid',[c,flute,guitar,strings,bass,kit])

if __name__ == '__main__':
    piano()
    ensemble()
