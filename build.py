#!/usr/bin/env python3
"""Builds the Android app from your own copy of the game, on Windows, macOS or Linux. See README.md.

Usage: python3 build.py PROJECT_FOLDER
"""
import glob, os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'tools'))
WORK, OUT, MOSH = (os.path.join(HERE, n) for n in ('work', 'out', 'theora_mosh'))
LOGS = os.path.join(WORK, 'logs')
WINDOWS, MAC = os.name == 'nt', sys.platform == 'darwin'
HOME = os.path.expanduser('~')
EXE = '.exe' if WINDOWS else ''
MOSH_LIB = 'game/post_processing/theora_mosh/bin/libtheora_mosh.android.template_release.arm64.so'

def say(text): print(f'\n== {text}', flush=True)
def stop(text): sys.exit(f'STOP: {text}')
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
def newest(pattern):
    number = lambda p: [int(n) for n in re.findall(r'\d+', os.path.basename(p))]
    return max(glob.glob(pattern), key=number, default=None)

class Tools:
    """Finds everything that has to be installed, and says what is missing."""
    def __init__(self):
        if sys.version_info < (3, 8): stop('this needs Python 3.8 or newer')
        env = os.environ.get
        self.godot = shutil.which(env('GODOT') or 'godot') or stop('Godot was not found. Set GODOT to the program')
        found = subprocess.run([self.godot, '--version'], capture_output=True, text=True, stdin=subprocess.DEVNULL).stdout.split()
        if not found or not found[-1].startswith('4.7.2.stable') or '.mono.' in found[-1]:
            stop(f'this needs the normal Godot 4.7.2, not {found[-1] if found else "this one"}. Set GODOT to the program'
                + (' whose name ends in _console.exe' if WINDOWS else ''))
        data = env('APPDATA') if WINDOWS else os.path.join(HOME, 'Library/Application Support') if MAC else env('XDG_DATA_HOME') or os.path.join(HOME, '.local/share')
        folder = env('GODOT_TEMPLATES') or os.path.join(data, 'godot' if not (WINDOWS or MAC) else 'Godot', 'export_templates', '4.7.2.stable')
        self.template = os.path.join(folder, 'android_release.apk')
        if not os.path.isfile(self.template): stop(f"Godot's 4.7.2 export templates are missing from {folder}")

        sdk = os.path.join(env('LOCALAPPDATA') or HOME, 'Android', 'Sdk') if WINDOWS else os.path.join(HOME, 'Library/Android/sdk' if MAC else 'Android/Sdk')
        self.sdk = os.path.abspath(env('ANDROID_HOME') or env('ANDROID_SDK_ROOT') or sdk)
        build_tools = newest(os.path.join(self.sdk, 'build-tools', '[0-9]*'))
        if not build_tools: stop(f'Android build-tools are missing from {self.sdk}. Set ANDROID_HOME if the SDK is elsewhere')
        self.apksigner = os.path.join(build_tools, 'lib', 'apksigner.jar')
        self.zipalign = os.path.join(build_tools, 'zipalign' + EXE)
        self.ndk = env('ANDROID_NDK_HOME') or newest(os.path.join(self.sdk, 'ndk', '[0-9]*'))
        if not self.ndk or not os.path.isfile(self.toolchain()): stop(f'the Android NDK is missing from {self.sdk}')

        # The SDK has its own CMake, with Ninja next to it.
        bundled = os.path.join(newest(os.path.join(self.sdk, 'cmake', '[0-9]*')) or 'none', 'bin')
        self.cmake = shutil.which('cmake') or shutil.which('cmake', path=bundled) or stop('CMake is missing. Install it, or the one in the Android SDK')
        ninja = shutil.which('ninja') or shutil.which('ninja', path=bundled)
        make = newest(os.path.join(self.ndk, 'prebuilt', '*', 'bin', 'make' + EXE))
        if ninja: self.generator = ['-G', 'Ninja', '-DCMAKE_MAKE_PROGRAM=' + ninja.replace('\\', '/')]
        elif make: self.generator = ['-G', 'MinGW Makefiles' if WINDOWS else 'Unix Makefiles', '-DCMAKE_MAKE_PROGRAM=' + make.replace('\\', '/')]
        else: stop('Ninja is missing. The CMake in the Android SDK comes with it')

        self.java = self.find_java() or stop('Java 17 or newer is missing. Set JAVA_HOME to the JDK')

    def toolchain(self): return os.path.join(self.ndk, 'build', 'cmake', 'android.toolchain.cmake')

    def find_java(self):
        places = [os.environ.get('JAVA_HOME')]
        if MAC:
            places.append(subprocess.run(['/usr/libexec/java_home', '-v', '17+'], capture_output=True, text=True).stdout.strip())
            places.append('/Applications/Android Studio.app/Contents/jbr/Contents/Home')
        elif shutil.which('java'): places.append(os.path.dirname(os.path.dirname(os.path.realpath(shutil.which('java')))))
        if WINDOWS: places.append(os.path.join(os.environ.get('ProgramFiles', ''), 'Android', 'Android Studio', 'jbr'))
        for home in places:
            if home and all(os.path.isfile(os.path.join(home, 'bin', n + EXE)) for n in ('java', 'keytool')): return home

def build_mosh(tools, project):
    sys.path.insert(0, MOSH)
    import fetch
    fetch.fetch()
    folder = os.path.join(MOSH, 'build', 'android')
    run('mosh', tools.cmake, '-S', MOSH, '-B', folder, *tools.generator, '-DCMAKE_BUILD_TYPE=Release',
        '-DCMAKE_TOOLCHAIN_FILE=' + tools.toolchain().replace('\\', '/'), '-DPython3_EXECUTABLE=' + sys.executable.replace('\\', '/'),
        '-DANDROID_ABI=arm64-v8a', '-DANDROID_PLATFORM=android-24', '-DANDROID_STL=c++_static')
    run('mosh', tools.cmake, '--build', folder, '--parallel', os.environ.get('JOBS', '2'), '--target', 'theora_mosh')
    library = os.path.join(project, MOSH_LIB)
    os.makedirs(os.path.dirname(library), exist_ok=True)
    shutil.copyfile(os.path.join(folder, 'libtheora_mosh.so'), library)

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
        log = self('export', '--export-release', 'Android', apk)
        if not os.path.isfile(apk) or not os.path.getsize(apk): print(tail(log)); stop(f'nothing was exported, see {log}')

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

def main(source):
    if not os.path.isfile(os.path.join(source, 'project.godot')): stop('give the folder of your recovered project, the one with project.godot in it')
    if not os.path.isdir(os.path.join(source, '.godot', 'imported')):
        stop(f'{source} has no .godot/imported folder. It has to be the folder as it was recovered, hidden files included')
    if (HERE + os.sep).startswith(os.path.realpath(source) + os.sep): stop('keep this repo outside of the project folder')
    tools = Tools()
    game, script = os.path.join(WORK, 'game'), lambda n: os.path.join(HERE, 'tools', n)
    shutil.rmtree(LOGS, ignore_errors=True)
    for folder in (LOGS, OUT): os.makedirs(folder, exist_ok=True)

    say('Copying the project')
    if os.path.exists(game): shutil.rmtree(game)
    # Left behind by an editor, with names too long for Windows.
    shutil.copytree(source, game, ignore=lambda folder, _: ['shader_cache', 'editor'] if os.path.basename(folder) == '.godot' else [])
    say('Changing it')
    import portpatch
    portpatch.apply(os.path.join(HERE, 'changes'), game)
    say('Drawing buttons and icons')
    run('pictures', sys.executable, script('make_buttons.py'), game, os.path.join(game, 'mobile', 'buttons'))
    run('pictures', sys.executable, script('make_launcher.py'), game)
    say('Building the datamosh library (slow the first time)')
    build_mosh(tools, game)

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
    say('Exporting')
    unsigned = os.path.join(WORK, 'unsigned.apk')
    if os.path.exists(unsigned): os.remove(unsigned)
    godot.export(unsigned)
    say('Signing')
    apk = os.path.join(OUT, 'SNAPTIC.apk')
    key = sign(tools, unsigned, apk)
    os.remove(unsigned)
    say(f'Done: {apk}')
    print(f'Keep {key}. Android only installs an update over the old app if both were signed with the same key.')

if __name__ == '__main__':
    if len(sys.argv) != 2 or sys.argv[1].startswith('-'): sys.exit(__doc__)
    main(os.path.abspath(sys.argv[1]))
