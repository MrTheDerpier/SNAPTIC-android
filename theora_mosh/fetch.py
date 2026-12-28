#!/usr/bin/env python3
"""Downloads the libraries TheoraMosh is built from into thirdparty/ and godot-cpp/."""
import hashlib, io, os, re, shutil, tarfile, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCES = {
    'thirdparty/libogg': ('https://downloads.xiph.org/releases/ogg/libogg-1.3.5.tar.gz', '7d89b65f3d0578f873b27ecf60deeb13fcfbd8aa248c77dfee034c30ded52193'),
    'thirdparty/libtheora': ('https://downloads.xiph.org/releases/theora/libtheora-1.2.0.tar.gz', '010d1788e7630dec09fae517b7967c399f39cf529aa46b6d962abe330586fd3e'),
    'godot-cpp': ('https://codeload.github.com/godotengine/godot-cpp/tar.gz/e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77', 'c359b9dea486327822464158298c15a531845a344aa0ece4f7bd35b663c824b9'),
}

def patched(files, patch):
    """Applies a unified diff to {name: bytes}. Every line has to be exactly where the diff says."""
    for part in re.split(r'^--- a/', patch, flags=re.M)[1:]:
        name = part.split('\t', 1)[0].split('\n', 1)[0]
        old, new, at = files[name].decode('latin-1').split('\n'), [], 0
        for hunk in re.split(r'^@@ -', part, flags=re.M)[1:]:
            head, body = hunk.split('\n', 1)
            start = int(re.match(r'\d+', head).group()) - 1
            new += old[at:start]; at = start
            for line in body.split('\n')[:-1]:
                kind, text = line[:1] or ' ', line[1:]
                if kind == '\\': continue
                if kind != '+':
                    if old[at] != text: raise SystemExit(f'STOP: {name} is not what the patch was made for')
                    at += 1
                if kind != '-': new.append(text)
        files[name] = '\n'.join(new + old[at:]).encode('latin-1')
    return files

def fetch():
    for folder, (url, expected) in SOURCES.items():
        target = os.path.join(HERE, folder); ready = os.path.join(target, '.ready')
        if os.path.exists(ready): continue
        print('  ' + url)
        with urllib.request.urlopen(url, timeout=300) as r: data = r.read()
        files = {}
        with tarfile.open(fileobj=io.BytesIO(data)) as t:
            for m in t:
                if m.isfile(): files[m.name.split('/', 1)[1]] = t.extractfile(m).read()
        # Of the contents, because GitHub may pack the same files differently another day.
        total = hashlib.sha256()
        for name in sorted(files): total.update(f'{name}\0{hashlib.sha256(files[name]).hexdigest()}\n'.encode())
        if total.hexdigest() != expected: raise SystemExit(f'STOP: {url} is not the expected version ({total.hexdigest()})')
        if folder.endswith('libtheora'):
            with open(os.path.join(HERE, 'thirdparty', 'libtheora-mosh.patch'), encoding='latin-1', newline='') as f: files = patched(files, f.read())
        shutil.rmtree(target, ignore_errors=True)
        for name, content in files.items():
            path = os.path.realpath(os.path.join(target, name))
            if not path.startswith(os.path.realpath(target) + os.sep): raise SystemExit('STOP: strange path in the archive')
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, 'wb') as f: f.write(content)
        open(ready, 'w').close()

if __name__ == '__main__': fetch()
