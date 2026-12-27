from pathlib import Path
import struct,base64,zlib,math
p=Path('app/src/debug/assets')
p.mkdir(exist_ok=True,parents=True)
for src in Path('ci').glob('*.b64'):
    (p/src.stem).write_bytes(base64.b64decode(src.read_text()))
def chunk(key,data):
    return struct.pack('>I',len(data))+key+data+struct.pack('>I',zlib.crc32(key+data))
def color(x,y,k):
    sun=(x-(70+43*k)%250)**2+(y-60)**2<21**2
    r=1 if y>106+18*math.sin(x*.03+k) else (.6 if y>83+14*math.sin(x*.04-k) else 0)
    a=[(131,185,203),(218,163,124),(157,171,203),(64,91,147)][k%4]
    return bytes([255,235,187] if sun and r==0 else [int(c*(1-r*.64)*(1-.2*y/192)) for c in a])
for k in range(1,9):
    data=b''.join(b'\0'+b''.join(color(x,y,k) for x in range(320)) for y in range(192))
    (p/('c%d.png'%k)).write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',320,192,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(data))+chunk(b'IEND',b''))
