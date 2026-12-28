#!/usr/bin/env python3
"""Checks everything the build does, without the game: downloading the tools, patching, drawing pictures,
exporting and signing a tiny project with the same Android settings, and unpacking that again."""
import json, os, shutil, sys, tempfile, zipfile
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [HERE, os.path.join(HERE, 'tools')]
import subprocess
import build, deps, png, portpatch, make_launcher

def put(root, path, data):
    path = os.path.join(root, path); os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f: f.write(data if isinstance(data, bytes) else data.encode())

print('patches')
with tempfile.TemporaryDirectory() as t:
    old, new, changes = (os.path.join(t, n) for n in ('old', 'new', 'changes'))
    before = 'one\ntwo is a line that is long enough to be found again\nthree é\nfour\n'
    after = 'one\nif new:\n\ttwo is a line that is long enough to be found again\nfour\nfive\n'
    put(old, 'a/b.gd', before); put(new, 'a/b.gd', after); put(old, 'a/gone.txt', 'x'); put(new, 'c/added.txt', 'new\n')
    put(t, 'plan.json', json.dumps({'patches': {'a/b.gd': 'a/b.gd'}, 'copies': {}, 'files': ['c/added.txt'], 'remove': ['a/gone.txt']}))
    portpatch.make(old, new, changes, os.path.join(t, 'plan.json'))
    assert 'long enough' not in open(os.path.join(changes, 'patches/a/b.gd.port'), encoding='utf-8').read()
    portpatch.apply(changes, old)
    assert open(os.path.join(old, 'a/b.gd'), 'rb').read() == after.encode() and os.path.exists(os.path.join(old, 'c/added.txt'))
    assert not os.path.exists(os.path.join(old, 'a/gone.txt'))
# Git must not have changed line endings.
for folder, _, names in os.walk(os.path.join(HERE, 'changes')):
    for n in names: assert b'\r\n' not in open(os.path.join(folder, n), 'rb').read(), n

print('mods')
sys.path.insert(0, os.path.join(HERE, 'mods'))
import mod
with tempfile.TemporaryDirectory() as t:
    for name in os.listdir(os.path.join(HERE, 'mods', 'examples')):
        info, files, bad, advice = mod.check(os.path.join(HERE, 'mods', 'examples', name))
        assert not bad and not advice and info['id'] == name, (name, bad, advice)
        mod.write_zip(files, os.path.join(t, 'a.zip')); assert mod.check(os.path.join(t, 'a.zip'))[1] == files
    os.chdir(t); mod.new('fresh'); assert not mod.check('fresh')[2]
    put(t, 'fresh/main.gd', 'extends Node\nfunc _mod_enable():\n\toption("nope")\nfunc _playerready(p):\n\tpass\n')
    assert len(mod.check('fresh')[2]) == 4, mod.check('fresh')[2]
    os.chdir(HERE)

print('tools')
tools = deps.Tools(yes=True)
print(json.dumps(vars(tools), indent=1))
project = os.path.join(build.WORK, 'game')
shutil.rmtree(build.WORK, ignore_errors=True); os.makedirs(build.LOGS); os.makedirs(build.OUT, exist_ok=True)

print('pictures')
figure = [(230,) * 3 + (255,) if (x-12)**2 + (y-10)**2 > 40 else (80,) * 3 + (255,) for y in range(25) for x in range(25)]
os.makedirs(os.path.join(project, 'art/textures')); png.save(os.path.join(project, 'art/textures/anon_icon.png'), 25, 25, figure)
make_launcher.main(project)
assert png.load(os.path.join(project, 'mobile/launcher/icon_192.png'))[:2] == (192, 192)

build.add_library(project)

print('export', flush=True)
changes = os.path.join(HERE, 'changes', 'files')
shutil.copyfile(os.path.join(changes, 'export_presets.cfg'), os.path.join(project, 'export_presets.cfg'))
put(project, 'project.godot', 'config_version=5\n\n[application]\n\nconfig/name="Test"\nrun/main_scene="res://main.tscn"\nconfig/features=PackedStringArray("4.7")\n\n[rendering]\n\ntextures/vram_compression/import_etc2_astc=true\n')
put(project, 'main.tscn', '[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://main.gd" id="1"]\n\n[node name="Main" type="Node"]\nscript = ExtResource("1")\n')
put(project, 'main.gd', 'extends Node\n\n\nfunc _ready() -> void :\n\tprint("hello")\n')
library = 'res://' + build.MOSH_LIB
put(project, 'game/post_processing/theora_mosh/theora_mosh.gdextension', '[configuration]\nentry_symbol = "theora_mosh_library_init"\ncompatibility_minimum = "4.5"\n\n[libraries]\n'
    f'android.debug.arm64 = "{library}"\nandroid.release.arm64 = "{library}"\n')
godot = build.Godot(tools, project)
godot('import', '--import')
unsigned, apk = os.path.join(build.WORK, 'unsigned.apk'), os.path.join(build.OUT, 'test.apk')
godot.export(unsigned)
build.sign(tools, unsigned, apk)
with zipfile.ZipFile(apk) as z:
    assert z.testzip() is None
    names = z.namelist()
    assert 'lib/arm64-v8a/' + os.path.basename(build.MOSH_LIB) in names and 'lib/arm64-v8a/libgodot_android.so' in names, names

print('unpacking', flush=True)
pack = os.path.join(build.WORK, 'test.pck')
godot('pack', '--export-pack', 'Android', pack)
again = build.recover(tools, pack)
for name in ('main.gd', 'main.tscn', 'project.godot'):
    text = open(os.path.join(again, name), 'rb').read()
    # The changes only fit if every system writes the same files.
    assert text and b'\r' not in text, name
assert b'print("hello")' in open(os.path.join(again, 'main.gd'), 'rb').read()
print('everything works, test.apk has', len(names), 'files')
