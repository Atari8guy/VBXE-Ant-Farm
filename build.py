#!/usr/bin/env python3
"""Build ANTFARM.XEX : assets -> ca65/ld65 -> Atari executable."""
import os, subprocess, struct, sys
H = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(H, 'build'); os.makedirs(B, exist_ok=True)
CC65 = os.environ.get('CC65BIN', '/home/claude/tools/cc65/bin')
def run(*a):
    r = subprocess.run(a, cwd=os.path.join(H, 'src'), capture_output=True, text=True)
    if r.returncode: print(r.stdout, r.stderr); sys.exit(1)
    if r.stderr.strip(): print(r.stderr.strip())
run(sys.executable, os.path.join(H, 'tools', 'gen_assets.py'))
run(f'{CC65}/ca65', '-g', '-o', '../build/antfarm.o', '-l', '../build/antfarm.lst', 'antfarm.s')
run(f'{CC65}/ld65', '-C', 'main.cfg', '-m', '../build/antfarm.map', '-Ln', '../build/antfarm.lbl', '-o', '../build/main.bin', '../build/antfarm.o')
run(f'{CC65}/ca65', '-o', '../build/loader.o', 'loader.s')
run(f'{CC65}/ld65', '-C', 'loader.cfg', '-o', '../build/loader.bin', '../build/loader.o')

def seg(start, data):
    return struct.pack('<HH', start, start + len(data) - 1) + data
out = b'\xff\xff'
out += seg(0x9F00, open(os.path.join(B, 'loader.bin'), 'rb').read())
SPRV, SKYV = 0x066000, 0x06E000
blobs = [(SPRV, open(os.path.join(B, 'sprites.bin'), 'rb').read()),
         (SKYV, open(os.path.join(B, 'sky.bin'), 'rb').read())]
CH = 3840
for base, data in blobs:
    for o in range(0, len(data), CH):
        chunk = data[o:o + CH]
        a = base + o
        out += seg(0x9FF0, bytes((a & 255, (a >> 8) & 255, a >> 16, len(chunk) & 255, len(chunk) >> 8)))
        out += seg(0x9000, chunk)
        out += seg(0x02E2, struct.pack('<H', 0x9F00))
main = open(os.path.join(B, 'main.bin'), 'rb').read()
out += seg(0x2000, main)
lbl = {}
for line in open(os.path.join(B, 'antfarm.lbl')):
    p = line.split()
    lbl[p[2].lstrip('.')] = int(p[1], 16)
out += seg(0x02E0, struct.pack('<H', lbl['start']))
open(os.path.join(B, 'ANTFARM.XEX'), 'wb').write(out)
print('main $2000-$%04X (%d bytes), XEX %d bytes' % (0x2000 + len(main) - 1, len(main), len(out)))
