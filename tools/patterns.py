#!/usr/bin/env python3
# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# The test pictures of VS mode (assets/patterns/*.mkv): drawn here, number by
# number, so what each patch asks of the monitor is known. PQ, BT.2020, 10
# bits; "sdr" is BT.709, 8 bits. Needs numpy, Pillow and ffmpeg with x265.
#   tools/patterns.py [folder]
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'assets/patterns')
W, H = 3840, 2160
TITLES = {'blacks': 'Blacks', 'peaks': 'Highlights', 'ramps': 'Gradients', 'motion': 'Motion', 'sdr': 'SDR'}
FONT = os.path.join(ROOT, 'assets/fonts/Figtree-Bold.ttf')

def pq(nits):
    y = np.clip(np.asarray(nits, float) / 10000, 0, 1) ** 0.1593017578125
    return ((0.8359375 + 18.8515625 * y) / (1 + 18.6875 * y)) ** 78.84375

def frame(ground=0.0):
    return np.full((H, W, 3), ground, np.float32)   # R'G'B', coded 0..1

def words(img, x, y, text, size, level, anchor='mm'):
    m = Image.new('L', (W, H)); ImageDraw.Draw(m).text((x, y), text, 255, ImageFont.truetype(FONT, size), anchor=anchor)
    a = np.asarray(m, np.float32)[..., None] / 255
    img[:] = img * (1 - a) + level * a

def planes(img, bits, k):
    kr, kb = k; r, g, b = img[..., 0], img[..., 1], img[..., 2]
    y = kr * r + (1 - kr - kb) * g + kb * b
    u, v = (b - y) / (2 * (1 - kb)), (r - y) / (2 * (1 - kr))
    s = 1 << (bits - 8)
    half = lambda p: p.reshape(H // 2, 2, W // 2, 2).mean((1, 3))
    t = np.uint16
    return b''.join(np.rint(p).astype(t).tobytes() for p in (16 * s + 219 * s * y, 128 * s + 224 * s * half(u), 128 * s + 224 * s * half(v)))

def encode(name, frames, fps, hdr, cll=1000, preset='medium', crf=8):
    space = ('bt2020', 'smpte2084', 'bt2020nc') if hdr else ('bt709', 'bt709', 'bt709')
    x = f'log-level=error:keyint=60:colorprim={space[0]}:transfer={space[1]}:colormatrix={space[2]}:range=limited:info=0' + (':lossless=1' if crf == 0 else '')
    if hdr:
        x += f':hdr10=1:repeat-headers=1:master-display=G(8500,39850)B(6550,2300)R(35400,14600)WP(15635,16450)L({cll}0000,1):max-cll={cll},{min(cll, 400)}'
    p = subprocess.Popen(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'yuv420p10le', '-s', f'{W}x{H}', '-r', str(fps), '-i', '-',
                          '-c:v', 'libx265', '-preset', preset, *(['-crf', str(crf)] if crf else []), '-pix_fmt', 'yuv420p10le', '-x265-params', x, '-tag:v', 'hvc1',
                          '-color_primaries', space[0], '-color_trc', space[1], '-colorspace', space[2], '-color_range', 'tv',
                          '-fflags', '+bitexact', '-map_metadata', '-1', '-metadata', 'title=' + TITLES[name], os.path.join(OUT, name + '.mkv')], stdin=subprocess.PIPE)
    for f in frames: p.stdin.write(f)
    p.stdin.close(); assert p.wait() == 0

B2020, B709 = (0.2627, 0.0593), (0.2126, 0.0722)
def still(name, img, hdr=True, cll=1000, seconds=120):
    raw = planes(img, 10, B2020 if hdr else B709)
    encode(name, (raw for _ in range(seconds * 5)), 5, hdr, cll, 'fast', 0)   # to the bit: a gradient with steps of its own would say nothing

def fmt(n): return f'{n:g}'

def blacks():
    img = frame(); steps = [0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5]
    for i, n in enumerate(steps):
        x, y = 320 + (i % 5) * 660, 620 + (i // 5) * 620
        img[y:y + 420, x:x + 560] = pq(n); words(img, x + 280, y + 480, fmt(n), 54, pq(12))
    words(img, W // 2, 330, 'cd/m²', 54, pq(12)); still('blacks', img)

def peaks():
    img = frame(); steps = [100, 203, 400, 600, 800, 1000, 1500, 2000, 4000, 10000]
    for i, n in enumerate(steps):
        x, y = 320 + (i % 5) * 660, 560 + (i // 5) * 680
        img[y:y + 360, x:x + 560] = pq(n)
        img[y + 90:y + 270, x + 190:x + 370] = pq(n * 0.9)   # (gone: the monitor has run out before it)
        words(img, x + 280, y + 430, fmt(n), 54, pq(60))
    words(img, W // 2, 330, 'cd/m²', 54, pq(60)); still('peaks', img, cll=4000)

def ramps():
    img = frame(); x = np.linspace(0, 1, W - 480); top = pq(1000)
    for i, c in enumerate([(1, 1, 1), (1, 0, 0), (0, 1, 0), (0, 0, 1)]):
        y = 260 + i * 430
        img[y:y + 340, 240:W - 240] = (x * top)[None, :, None] * np.array(c, np.float32)
    for n in (0.1, 1, 10, 100, 1000):
        px = 240 + (W - 480) * float(pq(n) / top); words(img, min(px, W - 240), 2030, fmt(n), 48, pq(60))
    still('ramps', img)

def sdr():
    img = frame()
    for i in range(10):   # 1..10 of 255 over black, 245..254 under white
        x = 320 + i * 320
        img[480:900, x:x + 270] = (i + 1) / 255; words(img, x + 135, 960, str(i + 1), 48, 0.35)
    img[1180:1780, 260:W - 260] = 1
    for i in range(10):
        x = 320 + i * 320
        img[1240:1660, x:x + 270] = (245 + i) / 255; words(img, x + 135, 1720, str(245 + i), 48, 0.3)
    still('sdr', img, hdr=False)

def motion():
    base = frame(pq(20)); n = 300; raws = []
    yy = 0
    kr, kb = B2020
    lo, hi = 64 + 876 * float(pq(20)), 64 + 876 * float(pq(203)); dark = 64 + 876 * float(pq(0.05))
    def f(i):
        y = np.full((H, W), round(lo), np.uint16)
        for row, step in enumerate((8, 16, 32)):   # pixels a frame: 480, 960, 1920 a second
            top = 240 + row * 600; x = (i * step) % W
            for k in range(12):
                a = (x + k * 24) % W; y[top:top + 420, a:a + 12] = round(hi if k % 2 == 0 else dark)
            y[top + 440:top + 446, :] = round(dark)
            for t in range(0, W, 240): y[top + 446:top + 476, t:t + 4] = round(hi)
        c = np.full((H // 2, W // 2), 512, np.uint16).tobytes()
        return y.tobytes() + c + c
    encode('motion', (f(i) for i in range(480)), 60, True, 400, 'superfast', 14)

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[2:]
    for f in (blacks, peaks, ramps, sdr, motion):
        if only and f.__name__ not in only: continue
        f(); print(f.__name__, os.path.getsize(os.path.join(OUT, f.__name__ + '.mkv')))
