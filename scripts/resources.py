"""Generate opaque iPad app icons using only the Python standard library."""
import math
import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[1] / "Resources"
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind+data)&0xffffffff)

def sample(x,y):
    # Blue/teal gradient, white speech bubble with a three-bar audio waveform.
    t=(x+y)/2
    bg=(int(20+17*t),int(55+89*t),int(100+80*t))
    dx=max(abs(x-.5)-.235,0); dy=max(abs(y-.465)-.16,0)
    bubble=dx*dx+dy*dy<.095**2
    tail=.28<x<.43 and .62<y<.78 and y<.78-(x-.28)*.95
    if bubble or tail:
        for px,h in ((.36,.075),(.5,.145),(.64,.1)):
            dx=max(abs(x-px)-.024,0); dy=max(abs(y-.465)-h+.024,0)
            if dx*dx+dy*dy<.025**2:return (35,111,173)
        return (242,250,255)
    return bg

def png(n):
    rows=[]
    for y in range(n):
        row=bytearray([0])
        for x in range(n):
            samples=[sample((x+a)/n,(y+b)/n) for a in (.125,.375,.625,.875) for b in (.125,.375,.625,.875)]
            row.extend(sum(p[c] for p in samples)//16 for c in range(3))
        rows.append(row)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",n,n,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"".join(rows),9))+chunk(b"IEND",b"")

if __name__=="__main__":
    ROOT.mkdir(exist_ok=True)
    for filename,n in (("Icon-76.png",76),("Icon-76@2x.png",152),("Icon-72.png",72),("Icon-72@2x.png",144),("Icon-Small-50.png",50),("Icon-Small-50@2x.png",100)):
        (ROOT/filename).write_bytes(png(n))
