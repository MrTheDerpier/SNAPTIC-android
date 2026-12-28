"""Draws the touch buttons in the style of the game's window buttons. Usage: make_buttons.py PROJECT OUT"""
import subprocess, sys, math, os
P, OUT = sys.argv[1:3]
def load(path, *ops):
    w, h = map(int, subprocess.check_output(['convert', path, *ops, '-format', '%w %h', 'info:']).split())
    d = subprocess.check_output(['convert', path, *ops, '-depth', '8', 'rgba:-'])
    return w, h, [tuple(d[i:i+4]) for i in range(0, len(d), 4)]
def save(name, D, px, scale=1):
    d = b''.join(bytes(p) for p in px)
    subprocess.run(['convert', '-size', f'{D}x{D}', '-depth', '8', 'rgba:-', '-filter', 'point', '-resize', f'{scale*100}%', f'PNG32:{OUT}/{name}.png'], input=d, check=True)
def column(state):
    # The middle of the title bar buttons: frame and gloss, from top to bottom.
    w, h, p = load(f'{P}/features/windows/window_ui/panels/top_bar/Maximize/Maximize{state}.png')
    return [p[y*w + 2][:3] for y in range(1, 16)], p[5*w + 3][:3], p[11*w + 3][:3]
W = (255, 255, 255)
STYLE = {'': (column('')[0], W, (0x8E,0x8E,0xBA), (0x5C,0x5C,0xA8)), '_pressed': (column('_hover')[0], (0xDD,0xDD,0xF8), (0x5C,0x5C,0x82), (0x3C,0x3C,0x70))}
def seg(px, py, ax, ay, bx, by):
    dx, dy = bx-ax, by-ay; t = max(0, min(1, ((px-ax)*dx+(py-ay)*dy)/(dx*dx+dy*dy)))
    return math.hypot(px-ax-t*dx, py-ay-t*dy)
def poly(pts, t): return lambda x, y: min(seg(x, y, *a, *b) for a, b in zip(pts, pts[1:])) <= t/2
def box(x0, y0, x1, y1): return lambda x, y: x0 <= x < x1 and y0 <= y < y1
def any_(*f): return lambda x, y: any(g(x, y) for g in f)
def but(f, g): return lambda x, y: f(x, y) and not g(x, y)
def disc(r, cy=0): return lambda x, y: math.hypot(x, y-cy) <= r
# Measured from the middle of the button, in pixels.
def chevrons(s): return any_(*[(lambda o: lambda x, y: abs(x) <= 13*s and -2.6*s <= y - o - abs(x)*.85 <= 2.6*s)(o) for o in (-13*s, -2*s)])
def camera(s):
    a, l, t = 8*s, 4*s, 2.2*s
    return any_(disc(2.3*s), lambda x, y: max(abs(x), abs(y)) <= a and max(abs(x), abs(y)) > a-t and min(abs(x), abs(y)) >= a-l-.5)
def question(s): 
    def f(x, y):
        x /= s; y /= s
        arc = 3.4 <= math.hypot(x, y+4.5) <= 7.4 and not (x < 0 and y > -4)
        return arc or (abs(x) <= 2 and -1 <= y <= 3.6 and not arc) or (abs(x) <= 2 and 6 <= y <= 10)
    return f
GLYPH = {
 'jump': (62, chevrons(1.35)), 'interact': (46, question(1.2)), 'camera': (34, camera(1)),
 'pause': (30, lambda x, y: 2 < abs(x) < 6 and abs(y) < 6),
 'windows': (30, but(box(-8,-6,8,6), box(-6,-3,6,4))),
 'dev': (26, any_(poly([(-3,-5),(-7,0),(-3,5)],2.4), poly([(3,-5),(7,0),(3,5)],2.4))),
 'terminal': (26, any_(poly([(-6,-4.5),(-1.5,0),(-6,4.5)],2.4), box(0,3,7,5.4))),
}
def ghost(x, y):
    body = math.hypot(x, y+1.5) <= 6.2 if y < -1.5 else abs(x) <= 6.2 and y < (5 if 1 < abs(x) < 4 else 7)
    eyes = -3.5 <= y < .5 and 1 <= abs(x) < 3
    return body and not eyes
def arrow(s, way):
    def f(x, y):
        x /= s; y = y/s*way
        return (-11 <= y <= 1 and abs(x) <= y + 11.5) or (1 < y <= 11 and abs(x) <= 4.5)
    return f
GLYPH['noclip'] = (26, ghost)
GLYPH['up'] = (62, arrow(1.25, 1))
GLYPH['down'] = (54, arrow(1.05, -1))
def button(D, state, glyph=None, ball=0):
    col, light, up, low = STYLE[state]; R = D/2; px = []
    n = len(col)
    g = [[bool(glyph and glyph(x+.5-R, y+.5-R)) for x in range(D)] for y in range(D)]
    mw, mh, mat = load(f'{P}/actors/player/art/textures/anon_matcap.png', '-resize', f'{ball}x{ball}!') if ball else (0,0,None)
    o = (D-ball)//2
    for y in range(D):
        for x in range(D):
            r = math.hypot(x+.5-R, y+.5-R)
            c = col[min(n-2, max(1, int(y/D*n)))]
            if r > R: px.append((0,0,0,0)); continue
            if r > R-1.05: px.append((0,0,0,255)); continue
            if r > R-2.2: c = col[0]
            elif y > D*.5 and r > R-3.4: c = tuple((a+b)//2 for a, b in zip(c, col[1]))
            if ball:
                b = math.hypot(x+.5-R, y+.5-R)
                if b <= ball/2: c = mat[(y-o)*mw + x-o][:3]
                if ball/2-.9 < b <= ball/2+.35: c = (0x20,0x20,0x2C)
                elif ball/2 < b <= ball/2+1.5: c = up if y < R else low
            elif g[y][x]: c = light
            elif any(0 <= y+j < D and 0 <= x+i < D and g[y+j][x+i] for i in (-1,0,1) for j in (-1,0,1)): c = up if y < R else low
            px.append((*c, 255))
    return px
for name, (D, f) in GLYPH.items():
    for s in STYLE: save(name+s, D, button(D, s, f))
for s in STYLE: save('marble'+s, 54, button(54, s, ball=34))
# In hints the buttons are shown at 128 pixels.
SMALL = {'jump': chevrons(.7), 'interact': question(.8), 'camera': camera(.95), 'pause': GLYPH['pause'][1], 'windows': GLYPH['windows'][1]}
for name, f in SMALL.items(): save(name+'_hint', 32, button(32, '', f), 4)
save('marble_hint', 32, button(32, '', ball=20), 4)
for s in STYLE: save('knob'+s, 36, button(36, s))
D, R, px = 82, 41, []
col = STYLE[''][0]
for y in range(D):
    for x in range(D):
        r = math.hypot(x+.5-R, y+.5-R)
        if r > R: c = (0,0,0,0)
        elif r > R-1.05: c = (0,0,0,255)
        elif r > R-4: c = (*col[min(len(col)-2, max(1, int(y/D*len(col))))], 255)
        elif r > R-5: c = (0x5C,0x5C,0xA8,255)
        else: c = (0x84,0x84,0xBC,95)
        px.append(c)
save('stick_base', D, px)
