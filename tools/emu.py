#!/usr/bin/env python3
"""Headless test harness: 6502 (py65) + minimal Atari OS stub + VBXE
(MEMAC A, blitter modes 0/1, XDL overlay render).  Not cycle exact for
the blitter (blits complete instantly) - used to check logic & visuals."""
import os, random, struct, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from py65.devices.mpu6502 import MPU

H = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(H, '..', 'build')

class Mem:
    def __init__(self, emu):
        self.e = emu
        self.ram = [0] * 0x10000
    def __getitem__(self, a):
        if 0x8000 <= a < 0x9000:
            e = self.e
            if e.mems & 0x80 and e.memc & 0x08 and (e.memc >> 4) == 8:
                return int(e.vram[((e.mems & 0x7F) << 12) | (a & 0xFFF)])
            return self.ram[a]
        if 0xD000 <= a < 0xD800:
            return self.e.io_read(a)
        return self.ram[a]
    def __setitem__(self, a, v):
        if 0x8000 <= a < 0x9000:
            e = self.e
            if e.mems & 0x80 and e.memc & 0x08 and (e.memc >> 4) == 8:
                e.vram[((e.mems & 0x7F) << 12) | (a & 0xFFF)] = v
                return
        if 0xD000 <= a < 0xD800:
            self.e.io_write(a, v); return
        if a >= 0xC000:
            return  # ROM
        self.ram[a] = v

class Emu:
    def __init__(self, pal=False, seed=1):
        self.vram = np.zeros(0x80000, dtype=np.uint8)
        self.memc = 0; self.mems = 0
        self.pal = np.zeros((4, 256, 3), dtype=np.uint8)
        self.csel = 0; self.psel = 0; self.rgb = [0, 0, 0]
        self.xdl = 0; self.vc = 0; self.bla = 0
        self.consol = 7
        self.is_pal = pal
        self.rng = random.Random(seed)
        self.mem = Mem(self)
        self.cpu = MPU(memory=self.mem)
        self.blits = 0; self.blit_px = 0
        self.frame = 0
        self.lbl = {}
        self._os()

    # ---------------------------------------------------------- io
    def io_read(self, a):
        if a in (0xD640,):
            return 0x10
        if a == 0xD641:
            return 0x24
        if a == 0xD653:
            return 0
        if 0xD740 <= a < 0xD760:
            return 0xFF
        if a == 0xD01F:
            return self.consol
        if a == 0xD014:
            return 0x01 if self.is_pal else 0x0F
        if a == 0xD20A:
            return self.rng.randrange(256)
        if a == 0xD40B:
            return 0
        return 0xFF
    def io_write(self, a, v):
        if not (0xD640 <= a < 0xD660):
            return
        r = a - 0xD640
        if r == 0: self.vc = v
        elif r in (1, 2, 3):
            sh = (r - 1) * 8
            self.xdl = (self.xdl & ~(0xFF << sh)) | (v << sh)
        elif r == 4: self.csel = v
        elif r == 5: self.psel = v & 3
        elif r in (6, 7):
            self.rgb[r - 6] = v
        elif r == 8:
            self.rgb[2] = v
            self.pal[self.psel, self.csel] = self.rgb
            self.csel = (self.csel + 1) & 255
        elif r in (0x10, 0x11, 0x12):
            sh = (r - 0x10) * 8
            self.bla = (self.bla & ~(0xFF << sh)) | (v << sh)
        elif r == 0x13:
            if v & 1: self.run_blit(self.bla & 0x7FFFF)
        elif r == 0x1E: self.memc = v
        elif r == 0x1F: self.mems = v

    # ---------------------------------------------------------- blitter
    def run_blit(self, a):
        V = self.vram
        for _ in range(4096):
            b = V[a:a + 21].astype(int)
            src = (b[0] | b[1] << 8 | b[2] << 16) & 0x7FFFF
            ssy = b[3] | (b[4] & 0x1F) << 8
            if ssy & 0x1000: ssy -= 0x2000
            ssx = b[5] if b[5] < 128 else b[5] - 256
            dst = (b[6] | b[7] << 8 | b[8] << 16) & 0x7FFFF
            dsy = b[9] | (b[10] & 0x1F) << 8
            if dsy & 0x1000: dsy -= 0x2000
            dsx = b[11] if b[11] < 128 else b[11] - 256
            w = (b[12] | (b[13] & 1) << 8) + 1
            h = b[14] + 1
            andm, xorm, ctl = int(b[15]), int(b[16]), int(b[20])
            mode = ctl & 7
            assert ssx in (0, 1) and dsx == 1, (hex(a), ssx, dsx)
            for y in range(h):
                s0 = src + y * ssy; d0 = dst + y * dsy
                if ssx == 1:
                    row = V[s0:s0 + w]
                else:
                    row = np.full(w, V[s0], dtype=np.uint8)
                row = (row & andm) ^ xorm
                if mode == 0:
                    V[d0:d0 + w] = row
                elif mode == 1:
                    m = row != 0
                    seg = V[d0:d0 + w]
                    seg[m] = row[m]
                else:
                    raise Exception('mode %d' % mode)
            self.blits += 1; self.blit_px += w * h
            if not ctl & 8: break
            a += 21
        else:
            raise Exception('runaway blit list')

    # ---------------------------------------------------------- os / loading
    def _os(self):
        r = self.mem.ram
        osb = open(os.path.join(B, 'fakeos.bin'), 'rb').read()
        for i, c in enumerate(osb): r[0xE400 + i] = c
        r[0xFFFA] = 0x8B; r[0xFFFB] = 0xE4
        r[0x0222] = 0x5F; r[0x0223] = 0xE4
        r[0x0224] = 0x62; r[0x0225] = 0xE4
        r[0x02F4] = 0xE0
        r[0x0278] = 0x0F; r[0x0284] = 1
        # font at $E000 (internal order)
        font = ImageFont.load_default()
        for code in range(128):
            if code < 64: ch = chr(code + 32)
            elif code < 96: ch = chr(code - 64)
            else: ch = chr(code)
            im = Image.new('1', (8, 8), 0)
            ImageDraw.Draw(im).text((1, -2), ch, fill=1, font=font)
            for y in range(8):
                v = 0
                for x in range(8):
                    v = v << 1 | (1 if im.getpixel((x, y)) else 0)
                r[0xE000 + code * 8 + y] = v

    def call(self, addr, limit=50_000_000):
        c = self.cpu
        c.sp = 0xFF
        ret = 0xE400 - 1   # 0xE400 holds 0 (BRK) - we stop when pc==0xE400
        self.mem.ram[0xE400] = 0x00
        c.stPushWord(ret)
        c.pc = addr
        n = 0
        while c.pc != 0xE400:
            c.step(); n += 1
            if n > limit: raise Exception('init timeout')

    def load_xex(self, path):
        d = open(path, 'rb').read()
        assert d[:2] == b'\xff\xff'
        i = 2; run = None
        while i < len(d):
            if d[i:i + 2] == b'\xff\xff': i += 2
            s, e = struct.unpack('<HH', d[i:i + 4]); i += 4
            data = d[i:i + e - s + 1]; i += e - s + 1
            for k, v in enumerate(data):
                self.mem.ram[s + k] = v
            if s <= 0x2E2 <= e:
                ini = self.mem.ram[0x2E2] | self.mem.ram[0x2E3] << 8
                self.call(ini)
            if s <= 0x2E0 <= e:
                run = self.mem.ram[0x2E0] | self.mem.ram[0x2E1] << 8
        return run

    def labels(self):
        for line in open(os.path.join(B, 'antfarm.lbl')):
            p = line.split(); self.lbl[p[2].lstrip('.')] = int(p[1], 16)

    # ---------------------------------------------------------- running
    def start(self, run):
        c = self.cpu
        c.sp = 0xFF; c.pc = run; c.p |= c.INTERRUPT
        w=self.lbl['wait_tick']; self.waits = {w+3, w+5}
        self.frame_cycles = 29868 if not self.is_pal else 35568
        self.next_vbi = c.processorCycles + self.frame_cycles
        self.busy = []

    def run_frames(self, n, maxinstr=3_000_000):
        """Run until n VBIs happened.  Idle wait loops fast-forward."""
        c = self.cpu
        menu_wait = self.lbl.get('menu')
        target = self.frame + n
        cnt = 0
        frame_start = c.processorCycles
        while self.frame < target:
            pc = c.pc
            if pc in self.waits and self.mem.ram[self.lbl['flip_tick']] == self.mem.ram[0x14]:
                # main loop idle -> jump to VBI
                self.busy.append(c.processorCycles - frame_start)
                c.processorCycles = max(c.processorCycles, self.next_vbi)
            if c.processorCycles >= self.next_vbi:
                c.nmi()
                self.next_vbi = c.processorCycles + self.frame_cycles
                self.frame += 1
                frame_start = c.processorCycles
                self.on_frame()
            c.step(); cnt += 1
            if cnt > maxinstr * n:
                raise Exception('stuck? pc=%04X' % c.pc)

    def on_frame(self):
        pass

    def peek(self, name, off=0):
        return self.mem.ram[self.lbl[name] + off]
    def peekw(self, name):
        return self.peek(name) | self.peek(name, 1) << 8
    def arr(self, name, n):
        a = self.lbl[name]
        return self.mem.ram[a:a + n]

    # ---------------------------------------------------------- display
    def render(self, path=None, scale=2, base=None):
        V = self.vram
        x = self.xdl & 0x7FFFF
        lines = []
        ov_adr = 0; step = 336; width = 336; pal = 1
        while True:
            ctl = int(V[x]) | int(V[x + 1]) << 8; x += 2
            rpt = 0
            if ctl & 0x20: rpt = int(V[x]); x += 1
            if ctl & 0x40:
                ov_adr = int(V[x]) | int(V[x + 1]) << 8 | int(V[x + 2]) << 16
                step = int(V[x + 3]) | int(V[x + 4]) << 8; x += 5
            if ctl & 0x80: x += 2
            if ctl & 0x100: x += 1
            if ctl & 0x200: x += 5
            if ctl & 0x400: x += 4
            if ctl & 0x800:
                a0 = int(V[x]); x += 2
                width = [256, 320, 336, 336][a0 & 3]; pal = (a0 >> 4) & 3
            gm = ctl & 2
            for _ in range(rpt + 1):
                if gm:
                    lines.append(V[ov_adr:ov_adr + width].copy()); ov_adr += step
                else:
                    lines.append(None)
            if ctl & 0x8000 or len(lines) > 300: break
        rows = [l for l in lines if l is not None]
        if base is not None:
            rows = [V[base + y * 336: base + y * 336 + 336] for y in range(200)]
        img = np.stack(rows)
        rgb = self.pal[pal][img]
        im = Image.fromarray(rgb, 'RGB')
        if scale != 1:
            im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
        if path: im.save(path)
        return im
