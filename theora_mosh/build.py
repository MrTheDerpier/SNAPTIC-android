#!/usr/bin/env python3
"""Compiles prebuilt/ again. Only needed after changing the source. Usage: build.py NDK_FOLDER

Needs CMake, and Ninja or Make. The included library was made with NDK 28.2.13676358."""
import os, shutil, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fetch

if len(sys.argv) != 2: sys.exit(__doc__)
fetch.fetch()
folder, name = os.path.join(HERE, 'build', 'android'), 'libtheora_mosh.android.template_release.arm64.so'
slashes = lambda p: os.path.abspath(p).replace('\\', '/')
subprocess.run(['cmake', '-S', HERE, '-B', folder, *(['-G', 'Ninja'] if shutil.which('ninja') else []), '-DCMAKE_BUILD_TYPE=Release',
    '-DCMAKE_TOOLCHAIN_FILE=' + slashes(os.path.join(sys.argv[1], 'build', 'cmake', 'android.toolchain.cmake')), '-DPython3_EXECUTABLE=' + slashes(sys.executable),
    '-DANDROID_ABI=arm64-v8a', '-DANDROID_PLATFORM=android-24', '-DANDROID_STL=c++_static'], check=True)
subprocess.run(['cmake', '--build', folder, '--target', 'theora_mosh'], check=True)
shutil.copyfile(os.path.join(folder, 'libtheora_mosh.so'), os.path.join(HERE, 'prebuilt', name))
