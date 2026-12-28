#!/usr/bin/env python3
"""Makes and checks mods for the Android version of SNAPTIC. See AGENTS.md.

  mod.py new ID              makes a folder with a small mod to start from
  mod.py check FOLDER...     looks for mistakes without the game
  mod.py pack FOLDER...      checks, and makes ID.zip next to the folder, ready to install
  mod.py test FOLDER...      runs it in the real game, without a window (needs ../build.py to have run once)

FOLDER can also be a zip. Give test several to install the mods that the last one needs first.

Options for test:
  --level NAME    level to try it in, default mirraxis (the real one). gym and test_room load faster.
                  none only tries it in the title screen
  --seconds N     give up after this long, default 300
  --window        show the game
  --project DIR   an unpacked, changed and imported game, default ../work/game
  --godot FILE    Godot 4.7.2, default the one that build.py downloaded
"""
import argparse, difflib, json, os, re, struct, subprocess, sys, tempfile, zipfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
API = 1
SKIP = ('.git', '.godot', '__pycache__', '__MACOSX', '.DS_Store', 'Thumbs.db')
GAME_FUNCTIONS = {'_mod_enabled', '_mod_disabled', '_title_opened', '_level_started', '_player_ready', '_option_changed'}

def files_of(source):
    """{path: content} of a folder or zip."""
    if os.path.isfile(source):
        with zipfile.ZipFile(source) as z:
            names = [n for n in z.namelist() if not n.endswith('/')]
            manifests = sorted((n for n in names if n.rsplit('/', 1)[-1] == 'mod.json' and n.count('/') <= 1), key=len)
            prefix = manifests[0][:-len('mod.json')] if manifests else ''
            return {n[len(prefix):]: z.read(n) for n in names if n.startswith(prefix)}
    out = {}
    for at, folders, names in os.walk(source):
        folders[:] = sorted(f for f in folders if f not in SKIP)
        for n in sorted(names):
            if n in SKIP or n.endswith(('.import', '.uid')): continue
            path = os.path.join(at, n)
            with open(path, 'rb') as f: out[os.path.relpath(path, source).replace(os.sep, '/')] = f.read()
    return out

def check(source):
    """Same rules as Mods.read_manifest() in the game, plus advice. Returns (info, files, mistakes, advice)."""
    if not os.path.exists(source): sys.exit(f'There is no {source}')
    files, bad, advice = files_of(source), [], []
    if 'mod.json' not in files: return {}, files, ['there is no mod.json'], []
    try: info = json.loads(files['mod.json'].decode('utf-8'))
    except ValueError as e: return {}, files, [f'mod.json is not valid JSON: {e}'], []
    if not isinstance(info, dict): return {}, files, ['mod.json has to be an object'], []
    number = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool)
    if not number(info.get('api')) or info['api'] < 1: bad.append(f'"api" is missing. The current one is {API}')
    elif info['api'] > API: bad.append(f'"api" is {info["api"]}, but this version of the game has {API}')
    for key in ('id', 'name', 'version'):
        if not isinstance(info.get(key), str) or not info[key].strip(): bad.append(f'"{key}" is missing')
    if isinstance(info.get('id'), str) and not re.fullmatch('[a-z0-9][a-z0-9_-]{1,39}', info['id']): bad.append('"id" can only have a-z, 0-9, - and _, and 2 to 40 of them')
    for key in ('author', 'description'):
        if not info.get(key): advice.append(f'"{key}" is empty, and the menu shows it')
    if info.get('website') and not str(info['website']).startswith('https://'): advice.append('"website" is ignored, because it does not start with https://')
    unknown = set(info) - {'api', 'id', 'name', 'version', 'author', 'description', 'website', 'main', 'icon', 'requires', 'options'}
    if unknown: advice.append(f'the game ignores {", ".join(sorted(unknown))}')
    if not isinstance(info.get('requires', []), list): bad.append('"requires" has to be a list of ids')

    keys = set()
    for o in info.get('options', []) if isinstance(info.get('options', []), list) else []:
        if not isinstance(o, dict) or not isinstance(o.get('key'), str) or not o['key']: bad.append('an option has no "key"'); continue
        name, kind, default = f'option "{o["key"]}"', o.get('type'), o.get('default')
        if o['key'] in keys: bad.append(f'{name} is there twice')
        keys.add(o['key'])
        if kind == 'toggle': fits = isinstance(default, bool)
        elif kind == 'text': fits = isinstance(default, str)
        elif kind == 'choice': fits = isinstance(o.get('choices'), list) and default in o['choices']
        elif kind == 'slider':
            low, high, step = o.get('min', 0), o.get('max', 1), o.get('step', .01)
            fits = all(map(number, (low, high, step, default))) and step > 0 and low <= default <= high
        else: bad.append(f'{name}: "type" has to be toggle, slider, choice or text'); continue
        if not fits: bad.append(f'{name}: "default" is missing or does not fit')

    main, icon = info.get('main', 'main.gd'), info.get('icon', 'icon.png')
    if main not in files: bad.append(f'{main} is missing')
    else:
        text = files[main].decode('utf-8', 'replace')
        if not re.search(r'^extends\s+Mod\b', text, re.M): bad.append(f'{main} has to start with "extends Mod"')
        if re.search(r'^func\s+_ready\b', text, re.M): advice.append(f'{main} has _ready(). _mod_enabled() is the safer place, since everything is set up by then')
        for hook in re.findall(r'^func\s+(_\w+)', text, re.M):
            close = [] if hook in GAME_FUNCTIONS else difflib.get_close_matches(hook, GAME_FUNCTIONS, 1, .85)
            if close: bad.append(f'{main}: {hook}() is never called. Did you mean {close[0]}()?')
        for key in set(re.findall(r'(?<![\w.])option\(\s*&?["\'](\w+)["\']', text)) - keys: bad.append(f'{main} asks for the option "{key}", which is not in mod.json')
    if icon not in files: advice.append(f'{icon} is missing, so the menu shows the game\'s logo')
    elif files[icon][:8] == b'\x89PNG\r\n\x1a\n':
        w, h = struct.unpack('>II', files[icon][16:24])
        if w != h: advice.append(f'{icon} is {w}x{h}. Square ones look best')
    elif files[icon][:2] != b'\xff\xd8' and files[icon][8:12] != b'WEBP': bad.append(f'{icon} is not a png, jpg or webp')
    for path, data in files.items():
        if '\\' in path or ':' in path: bad.append(f'{path}: name does not work on every system')
        if path.endswith(('.gd', '.tscn', '.tres')):
            text = data.decode('utf-8', 'replace')
            if re.search(r'^class_name\b', text, re.M): bad.append(f'{path}: class_name does not work in mods. Use const Name = preload("file.gd")')
            if 'uid://' in text and path.endswith('.tscn'): advice.append(f'{path}: uid:// only works for files of the game')
        if path.endswith(('.dll', '.so', '.exe', '.apk')): advice.append(f'{path}: native code does not load in the Android app')
    return info, files, bad, advice

def report(source):
    info, files, bad, advice = check(source)
    for text in bad: print(f'  MISTAKE  {text}')
    for text in advice: print(f'  advice   {text}')
    print(f'{source}: ' + (f'{len(bad)} mistakes' if bad else f'{info["id"]} {info["version"]} is fine'))
    return info, files, bad

def write_zip(files, path):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        # Same files, same zip, whenever it was made.
        for name in sorted(files): z.writestr(zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0)), files[name], zipfile.ZIP_DEFLATED)

def pack(source):
    info, files, bad = report(source)
    if bad: return None
    path = os.path.join(os.path.dirname(os.path.abspath(source)), info['id'] + '.zip')
    write_zip(files, path)
    print(f'  made {path}, {os.path.getsize(path) // 1024 + 1} KB')
    return path

def new(name):
    if not re.fullmatch('[a-z0-9][a-z0-9_-]{1,39}', name): sys.exit('The id can only have a-z, 0-9, - and _, and 2 to 40 of them')
    if os.path.exists(name): sys.exit(f'{name} exists already')
    os.makedirs(name)
    info = {'api': API, 'id': name, 'name': name.replace('-', ' ').replace('_', ' ').title(), 'version': '1.0', 'author': '', 'description': '',
        'options': [{'key': 'message', 'type': 'text', 'label': 'Message', 'default': 'Hello from a mod'}]}
    with open(os.path.join(name, 'mod.json'), 'w', encoding='utf-8', newline='\n') as f: f.write(json.dumps(info, indent='\t') + '\n')
    with open(os.path.join(name, 'main.gd'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('extends Mod\n\n\nfunc _player_ready(player: Player) -> void:\n\ttoast(option("message"))\n')
    side = 64
    rows = b''.join(b'\0' + b''.join(bytes((90 + 2*y, 90 + 2*y, 235)) if 4 <= x < 60 and 4 <= y < 60 else b'\0\0\0' for x in range(side)) for y in range(side))
    chunk = lambda kind, body: struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))
    with open(os.path.join(name, 'icon.png'), 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', side, side, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
    print(f'Made {name}/. Next: change it, then mod.py pack {name}')

def test(args):
    project = os.path.abspath(args.project)
    if not os.path.isfile(os.path.join(project, 'mobile', 'mods', 'mod_test.gd')) or not os.path.isdir(os.path.join(project, '.godot', 'imported')):
        sys.exit(f'There is no game to test with in {project}. Run build.bat or build.sh once, it leaves one there')
    godot = args.godot
    if not godot:
        sys.path.insert(0, os.path.join(REPO, 'tools'))
        import deps
        godot = deps.Tools().godot
    with tempfile.TemporaryDirectory() as home:
        zips = []
        for i, source in enumerate(args.mods):
            info, files, bad = report(source)
            if bad: return 1
            zips.append(os.path.join(home, f'{i}.zip')); write_zip(files, zips[-1])
        # A home of its own, so this neither sees nor touches anything you have saved.
        env = dict(os.environ, SNAPTIC_MOD_TEST='\n'.join(zips), SNAPTIC_MOD_LEVEL='' if args.level == 'none' else args.level, SNAPTIC_MOD_TIMEOUT=str(args.seconds))
        env.update({k: home for k in ('APPDATA', 'LOCALAPPDATA', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_CACHE_HOME') + (('HOME',) if sys.platform == 'darwin' else ())})
        log = os.path.join(home, 'log.txt')
        with open(log, 'wb') as f:
            try: subprocess.run([godot] + ([] if args.window else ['--headless']) + ['--path', project], stdin=subprocess.DEVNULL, stdout=f, stderr=f, env=env, timeout=args.seconds + 120)
            except subprocess.TimeoutExpired: print('  BAD the game hung')
        with open(log, encoding='utf-8', errors='replace') as f: lines = f.read().splitlines()
    told = [l[9:] for l in lines if l.startswith('MOD_TEST ')]
    print('\n'.join('  ' + l for l in told))
    if told and told[-1].startswith('done, 0 bad'): print('It works.'); return 0
    if not told or not told[-1].startswith('done'): print('The game crashed or never got there. The end of its log:\n' + '\n'.join(lines[-25:]))
    return 1

def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter, add_help=True, usage=argparse.SUPPRESS)
    p.add_argument('do', choices=['new', 'check', 'pack', 'test']); p.add_argument('mods', nargs='+')
    p.add_argument('--level', default='mirraxis'); p.add_argument('--seconds', type=int, default=300); p.add_argument('--window', action='store_true')
    p.add_argument('--project', default=os.path.join(REPO, 'work', 'game')); p.add_argument('--godot')
    args = p.parse_args()
    if args.do == 'test': return test(args)
    if args.do == 'new': return [new(m) for m in args.mods] and 0
    return int(any([(pack(m) is None if args.do == 'pack' else bool(report(m)[2])) for m in args.mods]))

if __name__ == '__main__': sys.exit(main())
