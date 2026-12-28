"""Just enough PNG for the build: read, write, resize. Pictures are (width, height, [(r, g, b, a), ...])."""
import math, struct, zlib

def load(path):
    data = open(path, 'rb').read()
    assert data[:8] == b'\x89PNG\r\n\x1a\n', f'{path} is not a PNG'
    at, packed, palette, clear = 8, b'', [], b''
    while at < len(data):
        size, kind = struct.unpack('>I4s', data[at:at+8]); body = data[at+8:at+8+size]; at += size + 12
        if kind == b'IHDR': w, h, depth, color, _, _, interlaced = struct.unpack('>IIBBBBB', body)
        elif kind == b'PLTE': palette = [tuple(body[i:i+3]) for i in range(0, size, 3)]
        elif kind == b'tRNS': clear = body
        elif kind == b'IDAT': packed += body
    assert depth == 8 and not interlaced, f'{path}: only plain 8 bit PNGs work'
    n = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color]
    raw, stride, last, px = zlib.decompress(packed), w * n, bytearray(w * n), []
    for y in range(h):
        start = y * (stride + 1); how = raw[start]; row = bytearray(raw[start+1:start+1+stride])
        for i in range(stride):
            a = row[i-n] if i >= n else 0; b = last[i]; c = last[i-n] if i >= n else 0
            if how == 1: row[i] = (row[i] + a) & 255
            elif how == 2: row[i] = (row[i] + b) & 255
            elif how == 3: row[i] = (row[i] + (a + b) // 2) & 255
            elif how == 4:
                p = a + b - c; pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
                row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        last = row
        for x in range(0, stride, n):
            v = row[x:x+n]
            if color == 0: px.append((v[0], v[0], v[0], 255))
            elif color == 2: px.append((*v, 255))
            elif color == 3: px.append((*palette[v[0]], clear[v[0]] if v[0] < len(clear) else 255))
            elif color == 4: px.append((v[0], v[0], v[0], v[1]))
            else: px.append(tuple(v))
    return w, h, px

def save(path, w, h, px):
    raw = b''.join(b'\0' + b''.join(bytes(p) for p in px[y*w:y*w+w]) for y in range(h))
    chunk = lambda kind, body: struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))

def smooth(picture, tw, th):
    """Resizes with a Lanczos filter."""
    w, h, px = picture
    def weights(size, target):
        scale = size / target; reach = 3 * max(scale, 1); out = []
        for t in range(target):
            mid = (t + .5) * scale; found = {}
            for i in range(math.floor(mid - reach), math.ceil(mid + reach) + 1):
                x = (i + .5 - mid) / max(scale, 1)
                k = 1 if x == 0 else math.sin(math.pi*x) * math.sin(math.pi*x/3) * 3 / (math.pi*x)**2 if abs(x) < 3 else 0
                j = min(max(i, 0), size - 1); found[j] = found.get(j, 0) + k
            total = sum(found.values()); out.append([(j, k / total) for j, k in found.items() if k])
        return out
    wide = weights(w, tw)
    rows = [[tuple(sum(px[y*w + j][c] * k for j, k in ws) for c in range(4)) for ws in wide] for y in range(h)]
    return tw, th, [tuple(min(max(round(sum(rows[j][x][c] * k for j, k in ws)), 0), 255) for c in range(4)) for ws in weights(h, th) for x in range(tw)]

def blocks(picture, tw, th):
    """Resizes without blending."""
    w, h, px = picture
    return tw, th, [px[(y*h//th)*w + x*w//tw] for y in range(th) for x in range(tw)]
