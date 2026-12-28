"""Downloads the programs the build needs into deps/. Nothing is installed on the computer itself, and
every download has to match the checksum of the version this was tested with."""
import hashlib, io, os, platform, shutil, stat, subprocess, sys, tarfile, urllib.request, zipfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEPS = os.path.join(HERE, 'deps')
WINDOWS, MAC = os.name == 'nt', sys.platform == 'darwin'
ARM = platform.machine().lower() in ('arm64', 'aarch64')
EXE = '.exe' if WINDOWS else ''
SYSTEM = 'windows' if WINDOWS else 'mac-arm' if MAC and ARM else 'mac' if MAC else 'linux'
TERMS = 'https://developer.android.com/studio/terms'

GORE = 'https://github.com/figurophobia/gore/releases/download/v0.5.0/'
GDRE = 'https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-'
GODOT = 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_'
JAVA = 'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_'
GOOGLE = 'https://dl.google.com/android/repository/'
# Name: {system: (address, checksum)}. The length of the checksum says which kind it is.
DOWNLOADS = {
    'gore': {
        'windows': (GORE + 'windows-x86_64.zip', '174d29f2c726e619dc26b1b34fc4980e99e471ec68c0c15d9d03fb0bdffb1d16'),
        'mac-arm': (GORE + 'macos-arm64.tar.gz', 'db56ca1161f31bcb02e7bb648761e9eafce408fa8b295a7f22b32cfeb53eb2d1'),
        'mac': (GORE + 'macos-x86_64.tar.gz', '511fa747b2e68fed067429f16ecad2a0a2326c18af3f649340aaa1228f307424'),
        'linux': (GORE + 'linux-x86_64.tar.gz', 'cf38a4e94a9dee8ee92c69253b168a10e539df416ecf40b06b10f517c4f298ca'),
    },
    'gdre': {
        'windows': (GDRE + 'windows.zip', 'af24c563eee501effb194d83595de64696c32547b2246034dbfb891a24bfa0ad'),
        'mac': (GDRE + 'macos.zip', 'a148b9509c2826fcc238e81c21005bf3128bdcee1a87c3f79ad943a205aa2170'),
        'linux': (GDRE + 'linux.zip', '3dc4f1244dda62e41e0c952ac00a69e60e07f3b0d5a211164806bf9d41a54758'),
    },
    'godot': {
        'windows': (GODOT + 'win64.exe.zip', '83decd58fdf67b9d657958a1ae6bf1929c20785315a81effe245874cdc57acb709bf868e00778a96984338c1b29dafdb453c6847747694621c6ecf5da2259993'),
        'mac': (GODOT + 'macos.universal.zip', '38aa16e5bba2083941fc5b3e54be0089bd4cc35e32415f5b9fd9a8a6a7b9818255d44532ea8ef94b5aef56c4b407c2d634fa4f657e4ebe681ebbf59b7bac69ca'),
        'linux': (GODOT + 'linux.x86_64.zip', '9aa00f7a605200940bce3027a567b782f49bd8e940dd06ae9e987bd65aee1b1467edd56ed84fcdcbdd44354bf613bdbb4e5d2913e925850368e150c59ed54c65'),
    },
    'java': {
        'windows': (JAVA + 'x64_windows_hotspot_21.0.13.1_2.zip', 'e15ee1e54a5a3b38027a09cedfa87bc3348d7dd3ce50866dd3d9671d7fffc6c1'),
        'mac-arm': (JAVA + 'aarch64_mac_hotspot_21.0.13.1_2.tar.gz', '848feb1906c7de79de4f8391636042193fbd46eff86e26299506c4656f62c260'),
        'mac': (JAVA + 'x64_mac_hotspot_21.0.13.1_2.tar.gz', '10cee6ba4cd83fd4613a3f0bb3ef9dddd68c68d5f3ccfcc7e456707c9e1eafe0'),
        'linux': (JAVA + 'x64_linux_hotspot_21.0.13.1_2.tar.gz', '18f44fab9065217f3ba61d0eef8a7b5f3c3713aa7293001b0d4ac10ede3850f0'),
    },
    'android/build-tools/36.0.0': {
        'windows': (GOOGLE + 'build-tools_r36_windows.zip', 'f16ccffd34de8790dede813a6c7d8e2c11a27b50'),
        'mac': (GOOGLE + 'build-tools_r36_macosx.zip', '199ae0047ee61e842f8ee0c6d3918e44fb9a1f83'),
        'linux': (GOOGLE + 'build-tools_r36_linux.zip', 'b0b6376977657e8ad9b969bacf4093601da2c6fb'),
    },
    'android/platform-tools': {
        'windows': (GOOGLE + 'platform-tools_r37.0.3-win.zip', '7fea85bc18d0480bc81d3603952d666f49496e5a'),
        'mac': (GOOGLE + 'platform-tools_r37.0.3-darwin.zip', 'd48920e2650321710b4d15d3acd9e277d59cd55b'),
        'linux': (GOOGLE + 'platform-tools_r37.0.3-linux.zip', 'e1579b288a7ae4e9bc28dedec6a154d78b3c04ed'),
    },
}
# All templates together are 1.2 GB. Only this file out of them is needed, so only its part is downloaded.
TEMPLATES, TEMPLATES_SIZE = GODOT + 'export_templates.tpz', 1281349702
TEMPLATE, TEMPLATE_SUM = 'android_release.apk', '6d1bb2cfa126a1b1c87e064a35b3cbd181bef0ec784dec1efd1d64dffa8be6cb'

def stop(text): sys.exit(f'STOP: {text}')
def matches(path, checksum):
    h = {40: hashlib.sha1, 64: hashlib.sha256, 128: hashlib.sha512}[len(checksum)]()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''): h.update(block)
    return h.hexdigest() == checksum

def part(url, first, last):
    """Bytes first to last of a file on the internet."""
    if shutil.which('curl'):
        done = subprocess.run(['curl', '-fsSL', '--retry', '4', '-r', f'{first}-{last}', url], stdout=subprocess.PIPE)
        data = done.stdout if not done.returncode else b''
    else:
        with urllib.request.urlopen(urllib.request.Request(url, headers={'Range': f'bytes={first}-{last}'}), timeout=300) as r: data = r.read(last - first + 1)
    if len(data) != last - first + 1: stop(f'could not download {url}. Check your internet connection and try again')
    return data

def download(url, checksum, path):
    print('  ' + url.rsplit('/', 1)[1], flush=True)
    try:
        # curl knows the certificates of the system, which Python on macOS may not.
        if shutil.which('curl'): subprocess.run(['curl', '-fL', '--retry', '4', '--progress-bar' if sys.stderr.isatty() else '-sS', '-o', path, url], check=True)
        else:
            with urllib.request.urlopen(url, timeout=300) as r, open(path, 'wb') as f: shutil.copyfileobj(r, f)
    except (OSError, subprocess.CalledProcessError) as e: stop(f'could not download {url} ({e}). Check your internet connection and try again')
    if not matches(path, checksum): os.remove(path); stop(f'{url} is damaged or was changed. Try again')

def unpack(path, target):
    """Like unzip and tar, but keeps programs executable and refuses to write anywhere else."""
    root = os.path.realpath(target) + os.sep
    def place(name):
        full = os.path.realpath(os.path.join(target, name))
        if not (full + os.sep).startswith(root): stop(f'strange path in {path}: {name}')
        return full
    links = []
    if path.endswith('.zip'):
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                full, mode = place(i.filename), i.external_attr >> 16
                if i.is_dir(): os.makedirs(full, exist_ok=True); continue
                os.makedirs(os.path.dirname(full), exist_ok=True)
                if stat.S_ISLNK(mode): links.append((z.read(i).decode(), full)); continue
                with z.open(i) as a, open(full, 'wb') as b: shutil.copyfileobj(a, b)
                if mode & 0o111 and not WINDOWS: os.chmod(full, 0o755)
    else:
        with tarfile.open(path) as t:
            for m in t:
                full = place(m.name)
                if m.isdir(): os.makedirs(full, exist_ok=True); continue
                os.makedirs(os.path.dirname(full), exist_ok=True)
                if m.issym(): links.append((m.linkname, full))
                elif m.isfile():
                    with t.extractfile(m) as a, open(full, 'wb') as b: shutil.copyfileobj(a, b)
                    if m.mode & 0o111 and not WINDOWS: os.chmod(full, 0o755)
    for to, full in links:
        place(os.path.relpath(os.path.join(os.path.dirname(full), to), root))
        os.symlink(to, full)

class Remote(io.RawIOBase):
    def __init__(self, url, size): self.url, self.size, self.at = url, size, 0
    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.at
    def seek(self, to, whence=0): self.at = to + (0, self.at, self.size)[whence]; return self.at
    def readinto(self, buffer):
        n = min(len(buffer), self.size - self.at)
        if n > 0: buffer[:n] = part(self.url, self.at, self.at + n - 1); self.at += n
        return max(n, 0)

def find(folder, name):
    for at, _, names in os.walk(folder):
        if name in names: return os.path.join(at, name)
    stop(f'{name} is missing from {folder}. Delete the deps folder and try again')

def agree(yes):
    note = os.path.join(DEPS, 'android', '.agreed')
    if os.path.exists(note): return
    print(f"Android's build tools come from Google, under these terms:\n  {TERMS}")
    if not yes:
        try: answer = input('Do you agree to them? [y/n] ')
        except EOFError: answer = ''
        if answer.strip().lower() not in ('y', 'yes'): stop('the app cannot be built without those tools')
    os.makedirs(os.path.dirname(note), exist_ok=True); open(note, 'w').close()

class Tools:
    """Paths of all programs, after downloading what is not there yet."""
    def __init__(self, yes=False):
        if not (WINDOWS or MAC) and (sys.platform != 'linux' or platform.machine() != 'x86_64'): stop('this needs Windows, macOS, or Linux on an x86_64 processor')
        os.makedirs(DEPS, exist_ok=True)
        wanted = {name: (d.get(SYSTEM) or d['mac']) for name, d in DOWNLOADS.items()}
        ready = lambda name: os.path.join(DEPS, name, '.ready')
        missing = [n for n, (_, checksum) in wanted.items() if not os.path.exists(ready(n)) or open(ready(n)).read() != checksum]
        if any(n.startswith('android/') for n in missing): agree(yes)
        for name in missing:
            url, checksum = wanted[name]; folder = os.path.join(DEPS, name)
            shutil.rmtree(folder, ignore_errors=True)
            file, fresh = os.path.join(DEPS, 'download' + ('.zip' if url.endswith('.zip') else '.tar.gz')), os.path.join(DEPS, 'unpacking')
            download(url, checksum, file)
            shutil.rmtree(fresh, ignore_errors=True); os.makedirs(fresh); unpack(file, fresh); os.remove(file)
            # Google's archives have one folder around everything.
            inner = os.path.join(fresh, os.listdir(fresh)[0]) if name.startswith('android/') else fresh
            os.makedirs(os.path.dirname(folder), exist_ok=True); os.rename(inner, folder)
            shutil.rmtree(fresh, ignore_errors=True)
            with open(ready(name), 'w') as f: f.write(checksum)
        at = lambda *p: os.path.join(DEPS, *p)
        self.template = at(TEMPLATE)
        if not os.path.exists(self.template):
            print(f'  {TEMPLATE} from {TEMPLATES.rsplit("/", 1)[1]}', flush=True)
            with zipfile.ZipFile(io.BufferedReader(Remote(TEMPLATES, TEMPLATES_SIZE), 1 << 24)) as z:
                with z.open('templates/' + TEMPLATE) as a, open(self.template + '.part', 'wb') as b: shutil.copyfileobj(a, b)
            if not matches(self.template + '.part', TEMPLATE_SUM): stop(f'{TEMPLATE} is damaged. Try again')
            os.replace(self.template + '.part', self.template)
        self.gore = find(at('gore'), 'gore' + EXE)
        self.gdre = find(at('gdre'), 'Godot RE Tools' if MAC else 'gdre_tools.exe' if WINDOWS else 'gdre_tools.x86_64')
        self.godot = find(at('godot'), 'Godot' if MAC else 'Godot_v4.7.2-stable_win64_console.exe' if WINDOWS else 'Godot_v4.7.2-stable_linux.x86_64')
        for program in (self.gore, self.gdre, self.godot):
            if not WINDOWS: os.chmod(program, 0o755)
        self.java = os.path.dirname(os.path.dirname(find(at('java'), 'java' + EXE)))
        self.sdk = at('android')
        self.apksigner = at('android', 'build-tools', '36.0.0', 'lib', 'apksigner.jar')
        self.zipalign = at('android', 'build-tools', '36.0.0', 'zipalign' + EXE)
