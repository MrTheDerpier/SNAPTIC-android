#!/usr/bin/env python3
"""Turns your own copy of the SNAPTIC Demo into an Android app: unpacks the game, applies the changes and
builds the APK. Downloads every program it needs into deps/. See README.md.

Usage: build [--yes] [SNAPTIC.EXE]

Without a file it looks for the game in your Steam library. --yes agrees to Google's terms for the
Android tools without asking.
"""
import glob, hashlib, os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'tools'))
import deps, portpatch
from deps import EXE, MAC, WINDOWS, stop

WORK, OUT = (os.path.join(HERE, n) for n in ('work', 'out'))
LOGS = os.path.join(WORK, 'logs')
STEAM_ID, KNOWN = '5273300', 'ee854e2eac29f38979b457a5bb7a61fb86f7922b0ba2aa7c8c9b3373f739aa63'
MOSH_LIB = 'game/post_processing/theora_mosh/bin/libtheora_mosh.android.template_release.arm64.so'

def say(text): print(f'\n== {text}', flush=True)
def tail(path):
    with open(path, encoding='utf-8', errors='replace') as f: return ''.join(f.readlines()[-15:])
def run(name, *command, env=None, check=True):
    """Runs a program with its output in work/logs."""
    path = os.path.join(LOGS, name + '.log')
    try:
        with open(path, 'ab') as log: code = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=log, stderr=log, env=env, timeout=7200).returncode
    except subprocess.TimeoutExpired: print(tail(path)); stop(f'that step hung for two hours, the whole log is in {path}')
    if check and code: print(tail(path)); stop(f'that step failed, the whole log is in {path}')
    return path

def find_game():
    """Looks through all Steam libraries."""
    home = os.path.expanduser('~')
    places = [os.path.join(home, p) for p in ('.local/share/Steam', '.steam/steam', '.var/app/com.valvesoftware.Steam/.local/share/Steam', 'snap/steam/common/.local/share/Steam', 'Library/Application Support/Steam')]
    if WINDOWS:
        import winreg
        for root, key, value in ((winreg.HKEY_CURRENT_USER, r'Software\Valve\Steam', 'SteamPath'), (winreg.HKEY_LOCAL_MACHINE, r'SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath')):
            try:
                with winreg.OpenKey(root, key) as k: places.append(winreg.QueryValueEx(k, value)[0])
            except OSError: pass
    for steam in list(places):
        try:
            with open(os.path.join(steam, 'steamapps', 'libraryfolders.vdf'), encoding='utf-8', errors='replace') as f:
                places += [p.replace('\\\\', '\\') for p in re.findall(r'"path"\s+"([^"]+)"', f.read())]
        except OSError: pass
    for library in places:
        try:
            with open(os.path.join(library, 'steamapps', f'appmanifest_{STEAM_ID}.acf'), encoding='utf-8', errors='replace') as f: folder = re.search(r'"installdir"\s+"([^"]+)"', f.read())
        except OSError: continue
        found = folder and glob.glob(os.path.join(glob.escape(os.path.join(library, 'steamapps', 'common', folder.group(1))), '[sS][nN][aA][pP][tT][iI][cC]*.exe'))
        if found: return found[0]
    stop('the game was not found. Install the free SNAPTIC Demo from Steam (steam://install/' + STEAM_ID + '), or add the path of\nyour snaptic.exe: ' + ('build.bat C:\\path\\to\\snaptic.exe' if WINDOWS else './build.sh /path/to/snaptic.exe'))

def recover(tools, exe):
    """Makes a Godot project out of the game, once."""
    project, raw, note = (os.path.join(WORK, n) for n in ('project', 'raw', 'project.txt'))
    h = hashlib.sha256()
    with open(exe, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''): h.update(block)
    checksum = h.hexdigest()
    if os.path.isfile(note) and open(note).read() == checksum: print('Already done'); return project
    if checksum != KNOWN: print('This is not the version of the game that the changes were made for. Trying anyway.')
    for folder in (project, raw): shutil.rmtree(folder, ignore_errors=True)
    if os.path.exists(note): os.remove(note)
    log = os.path.join(LOGS, 'recover.log')
    try:
        run('recover', tools.gore, 'extract', exe, '-o', raw)
        run('recover', tools.gore, 'recover', raw, '-o', project, '--gdre', tools.gdre)
    finally:
        # People post logs, and the game's key has no business in there.
        if os.path.exists(log):
            with open(log, 'rb') as f: text = f.read()
            with open(log, 'wb') as f: f.write(re.sub(rb'(?i)(?<![0-9a-f])[0-9a-f]{64}(?![0-9a-f])', b'<hidden>', text))
    if not os.path.isfile(os.path.join(project, 'project.godot')): print(tail(log)); stop(f'the game could not be unpacked, see {log}')
    shutil.rmtree(raw, ignore_errors=True)
    with open(note, 'w') as f: f.write(checksum)
    return project

class Godot:
    """Runs Godot with settings of its own, so yours stay as they are."""
    def __init__(self, tools, project):
        self.tools, self.project = tools, project
        home = os.path.join(WORK, 'home')
        config = os.path.join(home, 'Library/Application Support/Godot' if MAC else 'Godot' if WINDOWS else 'godot')
        os.makedirs(config, exist_ok=True)
        slashes = lambda p: p.replace('\\', '/')
        with open(os.path.join(config, 'editor_settings-4.7.tres'), 'w', encoding='utf-8', newline='\n') as f:
            f.write('[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
                f'export/android/java_sdk_path = "{slashes(tools.java)}"\nexport/android/android_sdk_path = "{slashes(tools.sdk)}"\n')
        self.env = dict(os.environ, JAVA_HOME=tools.java, ANDROID_HOME=tools.sdk)
        names = ['APPDATA', 'LOCALAPPDATA'] if WINDOWS else ['HOME'] if MAC else ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_CACHE_HOME']
        self.env.update({n: home for n in names})

    def __call__(self, name, *options, **extra):
        # It prints errors about editor plugins that aren't in the game, and may fail because of them.
        # Those are harmless, so the build looks at the results instead.
        return run(name, self.tools.godot, '--headless', '--path', self.project, *options, env=dict(self.env, **extra), check=False)

    def export(self, apk):
        presets = os.path.join(self.project, 'export_presets.cfg')
        with open(presets, encoding='utf-8') as f: text = f.read()
        text = re.sub(r'^custom_template/release=.*$', lambda _: f'custom_template/release="{self.tools.template}"'.replace('\\', '/'), text, flags=re.M)
        with open(presets, 'w', encoding='utf-8', newline='\n') as f: f.write(text)
        if os.path.exists(apk): os.remove(apk)
        log = self('export', '--export-release', 'Android', apk)
        if not os.path.isfile(apk) or not os.path.getsize(apk): print(tail(log)); stop(f'nothing was exported, see {log}')

def add_library(project):
    library = os.path.join(project, MOSH_LIB)
    os.makedirs(os.path.dirname(library), exist_ok=True)
    shutil.copyfile(os.path.join(HERE, 'theora_mosh', 'prebuilt', os.path.basename(MOSH_LIB)), library)

def sign(tools, unsigned, signed):
    java, keytool = (os.path.join(tools.java, 'bin', n + EXE) for n in ('java', 'keytool'))
    key = os.environ.get('KEYSTORE') or os.path.join(HERE, 'work.keystore')
    env = dict(os.environ); env.setdefault('KEYSTORE_PASS', 'snaptic')
    if not os.path.exists(key):
        run('sign', keytool, '-genkeypair', '-keystore', key, '-storepass:env', 'KEYSTORE_PASS', '-keypass:env', 'KEYSTORE_PASS',
            '-alias', 'snaptic', '-keyalg', 'RSA', '-keysize', '3072', '-validity', '10000', '-dname', 'CN=My own build', env=env)
    run('sign', java, '-jar', tools.apksigner, 'sign', '--v4-signing-enabled', 'false', '--ks', key, '--ks-pass', 'env:KEYSTORE_PASS', '--out', signed, unsigned, env=env)
    run('sign', java, '-jar', tools.apksigner, 'verify', signed)
    run('sign', tools.zipalign, '-c', '-P', '16', '4', signed)
    return key

def main(exe, yes):
    if WINDOWS and len(HERE) > 80: stop(f'some of the game\'s file names are so long that this folder has to be closer to the drive, like C:\\snaptic. It is in\n{HERE}')
    exe = os.path.abspath(exe) if exe else find_game()
    if not os.path.isfile(exe): stop(f'there is no file {exe}')
    if shutil.disk_usage(HERE).free < 4 << 30: stop('this needs 4 GB of free disk space')
    print('Game: ' + exe)
    game, script = os.path.join(WORK, 'game'), lambda n: os.path.join(HERE, 'tools', n)
    shutil.rmtree(LOGS, ignore_errors=True)
    for folder in (LOGS, OUT): os.makedirs(folder, exist_ok=True)

    say('Getting the tools (about 350 MB the first time)')
    tools = deps.Tools(yes)
    say('Unpacking the game')
    project = recover(tools, exe)
    say('Changing it')
    if os.path.exists(game): shutil.rmtree(game)
    shutil.copytree(project, game)
    portpatch.apply(os.path.join(HERE, 'changes'), game)
    add_library(game)
    run('pictures', sys.executable, script('make_buttons.py'), game, os.path.join(game, 'mobile', 'buttons'))
    run('pictures', sys.executable, script('make_launcher.py'), game)

    godot = Godot(tools, game)
    say('Importing (slow)')
    godot('import', '--import')
    say("Preparing the level's shapes")
    log = godot('bake', '-s', 'res://mobile/bake_shapes.gd')
    for name in ('ready_shapes', 'prepared_shapes'):
        if not os.path.isfile(os.path.join(game, 'mobile', name + '.res')): print(tail(log)); stop(f'{name}.res was not made, see {log}')
    say('Checking every script and scene')
    log = godot('check', '--editor', PORT_CHECK='1')
    with open(log, encoding='utf-8', errors='replace') as f: lines = [l.strip() for l in f if l.startswith('PORT_CHECK')]
    print('\n'.join(lines))
    if not lines or not lines[-1].endswith(' 0 bad'): stop(f'some files do not load, see {log}')
    say('Making the app')
    unsigned, apk = os.path.join(WORK, 'unsigned.apk'), os.path.join(OUT, 'SNAPTIC.apk')
    godot.export(unsigned)
    key = sign(tools, unsigned, apk)
    os.remove(unsigned)
    shutil.rmtree(game, ignore_errors=True)
    say(f'Done: {apk}')
    print(f'Copy it to your phone and open it there.\nKeep {key}. Android only installs an update over the old app if both were signed with the same key.')

if __name__ == '__main__':
    options = [a for a in sys.argv[1:] if a.startswith('-')]; files = [a for a in sys.argv[1:] if not a.startswith('-')]
    if len(files) > 1 or set(options) - {'--yes'}: sys.exit(__doc__)
    try: main(files[0] if files else None, '--yes' in options)
    except KeyboardInterrupt: stop('cancelled')
