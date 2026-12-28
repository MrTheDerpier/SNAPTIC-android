#!/usr/bin/env python3
"""Draws the launcher icons from the game's own icon. Usage: make_launcher.py PROJECT"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png

BACK, CELLS = 230, 32
# Finer pixels than the 25 of the original: how many of its pixels one of ours covers, and where they start.
STEP, LEFT, TOP = 0.7958, 0.079, -0.065
# The icon shows 720/23.42 of our pixels and starts a quarter pixel in.
SHOWN, SKIPPED = 30.743, 0.244

def cells(path):
    small = png.load(path)
    grey, source = ([p[0] for p in q[2]] for q in (png.smooth(small, 200, 200), small))
    def at(u, v):
        # The filter overshoots next to hard edges. Nothing may be brighter or darker than its surroundings.
        near = [source[min(max(math.floor(v - .5) + j, 0), 24) * 25 + min(max(math.floor(u - .5) + i, 0), 24)] for i in (0, 1) for j in (0, 1)]
        return min(max(sharp(u, v), min(near)), max(near))
    def sharp(u, v):
        u, v = (min(max(k * 8 - .5, 0), 198.99) for k in (u, v))
        a, b = int(u), int(v); f, g = u - a, v - b; i = b * 200 + a
        return (grey[i]*(1-f) + grey[i+1]*f)*(1-g) + (grey[i+200]*(1-f) + grey[i+201]*f)*g
    grid = [[round(at(LEFT + (x+.5)*STEP, TOP + (y+.5)*STEP)) for x in range(CELLS)] for y in range(CELLS)]
    # Everything around the figure gets one even colour.
    todo, outside = [(0, 0), (CELLS-1, 0), (0, CELLS//2), (CELLS-1, CELLS//2)], set()
    while todo:
        x, y = todo.pop()
        if (x, y) in outside or not (0 <= x < CELLS and 0 <= y < CELLS) or abs(grid[y][x] - BACK) > 14: continue
        outside.add((x, y)); grid[y][x] = BACK
        todo += [(x+1, y), (x-1, y), (x, y+1), (x, y-1)]
    return grid, outside

def draw(size, inner, pixel):
    """The icon at [inner] pixels in the middle of [size], with its edges stretched outwards."""
    gap = (size - inner) // 2
    def cell(i): return int(min(max(i - gap, 0), inner - 1) / inner * SHOWN + SKIPPED)
    line = [cell(i) for i in range(size)]
    return size, size, [pixel(x, y) for y in line for x in line]

def main(project):
    out = os.path.join(project, 'mobile', 'launcher'); os.makedirs(out, exist_ok=True)
    grid, outside = cells(os.path.join(project, 'art', 'textures', 'anon_icon.png'))
    def grey(x, y): return (grid[y][x],) * 3 + (255,)
    def white(x, y):
        # Android colours this one in itself: the darker the picture, the more solid.
        dark = min((255 - grid[y][x]) / 255 / .7, 1)
        return (255, 255, 255, 0 if (x, y) in outside else round((dark * .55 + .45) * 255))
    for name, picture in {
        'icon_192': draw(192, 192, grey), 'icon_512': draw(512, 512, grey),
        'foreground_432': draw(432, 288, grey), 'monochrome_432': draw(432, 288, white),
        'background_432': (432, 432, [(BACK, BACK, BACK, 255)] * 432 * 432),
    }.items(): png.save(os.path.join(out, name + '.png'), *picture)

if __name__ == '__main__': main(sys.argv[1])
