#!/usr/bin/env python3
"""Changes to game files, stored without quoting the game.

A normal diff repeats lines of the original. These .port files only say which lines to take from
your own copy, and hold the lines that are new:

    = 10-45          take lines 10 to 45 of your file
    + text           a new line
    ~ [[7,0,31],"x"] a new line made of pieces: characters 0 to 31 of your line 7, then "x"

Usage: portpatch.py apply CHANGES PROJECT
       portpatch.py make OLD NEW CHANGES BASES   (OLD and NEW are project folders)
"""
import difflib, hashlib, json, os, shutil, sys

PIECE = 20  # From this many equal characters on, a new line points at the original instead.
sha = lambda data: hashlib.sha256(data).hexdigest()
def read(*p):
    with open(os.path.join(*p), 'rb') as f: return f.read()
def write(data, *p):
    path = os.path.join(*p); os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f: f.write(data)
def inside(root, path):
    full = os.path.realpath(os.path.join(root, path)); root = os.path.realpath(root)
    if not full.startswith(root + os.sep): sys.exit(f'Refusing a path outside the project: {path}')
    return full

def rebuild(old, patch):
    lines, out = old.split('\n'), []
    for row in patch.split('\n')[1:]:
        kind, rest = row[:1], row[2:]
        if kind == '=':
            a, b = map(int, rest.split('-')); out += lines[a-1:b]
        elif kind == '+': out.append(rest)
        elif kind == '~': out.append(''.join(p if isinstance(p, str) else lines[p[0]-1][p[1]:p[2]] for p in json.loads(rest)))
        elif row: raise ValueError(row)
    return '\n'.join(out)

def pieces(text, old, near):
    """Splits a new line into parts found in the original and parts that are not."""
    best = None
    for n in near:
        m = difflib.SequenceMatcher(None, old[n], text, False).find_longest_match()
        if m.size >= PIECE and (not best or m.size > best[0]): best = (m.size, n, m.a, m.b)
    if not best: return [text] if text else []
    size, n, a, b = best
    return pieces(text[:b], old, near) + [[n+1, a, a+size]] + pieces(text[b+size:], old, near)

def describe(old, new):
    old, new = old.split('\n'), new.split('\n')
    where = {}
    for i, l in enumerate(old): where.setdefault(l, i)
    rows, run = [], None
    def flush():
        nonlocal run
        if run: rows.append(f'= {run[0]+1}-{run[1]+1}')
        run = None
    def take(i):
        nonlocal run
        if run and run[1] + 1 == i: run[1] = i
        else: flush(); run = [i, i]
    steps = difflib.SequenceMatcher(None, old, new, False).get_opcodes()
    # Lines worth searching for pieces of each new line. Only remembers what the new lines contain:
    # levels are 20 MB of text, and an index of everything in them takes gigabytes.
    shingles = {l[k:k+10]: set() for tag, _, _, c, d in steps if tag != 'equal' for l in new[c:d] if l not in where for k in range(0, max(0, len(l) - 9))}
    if shingles:
        for i, l in enumerate(old):
            for k in range(0, max(0, len(l) - 9)):
                if l[k:k+10] in shingles: shingles[l[k:k+10]].add(i)
    for tag, a, b, c, d in steps:
        if tag == 'equal':
            for i in range(a, b): take(i)
            continue
        for l in new[c:d]:
            if len(l.strip()) >= 8 and l in where: take(where[l]); continue
            flush()
            hits = {}
            for k in range(0, max(0, len(l) - 9)):
                for i in shingles.get(l[k:k+10], ()): hits[i] = hits.get(i, 0) + 1
            near = sorted(hits, key=lambda i: -hits[i])[:12]
            parts = pieces(l, old, near)
            rows.append('+ ' + l if all(isinstance(p, str) for p in parts) else '~ ' + json.dumps(parts, ensure_ascii=False))
    flush()
    return '\n'.join(rows)

def make(old, new, changes, bases):
    """bases: {new file: original it was derived from}, plus files to copy, generate or remove."""
    plan = json.loads(read(bases))
    index = {'copies': plan['copies'], 'remove': plan['remove'], 'patches': {}}
    try: ready = json.loads(read(changes, 'index.json'))['patches']
    except OSError: ready = {}
    shutil.rmtree(os.path.join(changes, 'files'), ignore_errors=True)
    for path in set(ready) - set(plan['patches']): os.remove(os.path.join(changes, 'patches', path + '.port'))
    for path, base in sorted(plan['patches'].items()):
        a, b = read(old, base), read(new, path)
        if ready.get(path) == {'from': base, 'before': sha(a), 'after': sha(b)}: index['patches'][path] = ready[path]; continue
        text = describe(a.decode(), b.decode())
        patch = f'# {path}\n{text}\n'
        assert rebuild(a.decode(), patch).encode() == b, path
        write(patch.encode(), changes, 'patches', path + '.port')
        index['patches'][path] = {'from': base, 'before': sha(a), 'after': sha(b)}
    for path in plan['files']: write(read(new, path), changes, 'files', path)
    write((json.dumps(index, indent=1) + '\n').encode(), changes, 'index.json')

def apply(changes, project):
    index = json.loads(read(changes, 'index.json'))
    bad = []
    for path, e in index['patches'].items():
        file = inside(project, e['from'])
        if not os.path.isfile(file): bad.append('missing    ' + e['from'])
        elif sha(read(file)) != e['before']: bad.append('different  ' + e['from'])
    for path, source in index['copies'].items():
        if not os.path.isfile(inside(project, source)): bad.append('missing    ' + source)
    if bad:
        print('\n'.join(sorted(set(bad))[:40]))
        sys.exit(f'STOP: {len(set(bad))} files are not what these changes were made for. See "Which files work" in the README. Nothing was changed.')
    done = {}
    for path, e in index['patches'].items():
        data = rebuild(read(project, e['from']).decode(), read(changes, 'patches', path + '.port').decode()).encode()
        if sha(data) != e['after']: sys.exit(f'STOP: {path} came out wrong. Nothing was changed.')
        done[path] = data
    for path, source in index['copies'].items(): done[path] = read(project, source)
    root = os.path.join(changes, 'files')
    for folder, _, names in os.walk(root):
        for n in names: done[os.path.relpath(os.path.join(folder, n), root)] = read(folder, n)
    for path, data in done.items(): write(data, inside(project, path))
    for path in index['remove']:
        full = inside(project, path)
        if os.path.isdir(full): shutil.rmtree(full)
        elif os.path.exists(full): os.remove(full)
    print(f'{len(index["patches"])} files changed, {len(done) - len(index["patches"])} added')

if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == 'apply': apply(*sys.argv[2:])
    elif len(sys.argv) == 6 and sys.argv[1] == 'make': make(*sys.argv[2:])
    else: sys.exit(__doc__)
