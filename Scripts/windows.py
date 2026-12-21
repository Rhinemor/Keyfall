#!/usr/bin/env python3
"""Build a native x64 or ARM64 app, ZIP and per-user installer with MinGW-w64 and NSIS 3."""
import argparse
import concurrent.futures
import hashlib
import os
from pathlib import Path
import plistlib
import shlex
import shutil
import struct
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
WIN = Path('Windows')
TOOLS = Path('.build/win')
DIST = Path('dist')
INFO = plistlib.loads(Path('Resources/Info.plist').read_bytes())
VERSION = INFO['CFBundleShortVersionString']
FULL = VERSION + '.' + INFO['CFBundleVersion']
FLAGS = '-std=c++17 -DUNICODE -D_UNICODE -DNOMINMAX -D_WIN32_WINNT=0x0A00 -O2 -Wall -Wextra -Wpedantic -static -IWindows'.split()
LIBS = '-ld2d1 -ldwrite -lwinmm -lole32 -luuid -lshell32 -lcomdlg32 -lwindowscodecs -lgdi32 -luser32'.split()


def configure(arch):
    global ARCH, BUILD, OBJ, APP, NAME, CXX, WINDRES
    ARCH = arch
    BUILD = TOOLS if arch == 'x64' else Path('.build/win-arm64')
    OBJ = BUILD / 'obj'
    APP = BUILD / 'package/Keyfall'
    NAME = f'Keyfall-{VERSION}-Windows-{arch}'
    if arch == 'x64':
        CXX = 'x86_64-w64-mingw32-g++'
        WINDRES = 'x86_64-w64-mingw32-windres'
    else:
        # Also support a project-local LLVM-MinGW without modifying the user's PATH.
        search = os.pathsep.join([os.environ.get('PATH', ''), str(ROOT / TOOLS / 'llvm-mingw/bin')])
        prefix = 'aarch64-w64-mingw32-'
        CXX = shutil.which(prefix + 'g++', path=search) or shutil.which(prefix + 'clang++', path=search)
        WINDRES = shutil.which(prefix + 'windres', path=search)
        if not CXX or not WINDRES:
            raise SystemExit('Install LLVM-MinGW in .build/win/llvm-mingw or add its bin directory to PATH.')


def verify_machine(exe):
    # Check the PE/COFF machine field before a mislabeled build can be distributed.
    with exe.open('rb') as binary:
        binary.seek(0x3c)
        binary.seek(struct.unpack('<I', binary.read(4))[0])
        signature, machine = struct.unpack('<4sH', binary.read(6))
    if signature != b'PE\x00\x00' or machine != {'x64': 0x8664, 'arm64': 0xaa64}[ARCH]:
        raise RuntimeError(f'{exe} is not a native {ARCH} Windows executable')


def changed(target, inputs):
    return not target.is_file() or any(
        not p.exists() or p.stat().st_mtime_ns > target.stat().st_mtime_ns for p in inputs)


def compile_one(src):
    # MinGW writes one make dependency rule per translation unit using -MMD.
    obj = OBJ / (src.stem + '.o')
    dep = obj.with_suffix('.d')
    if dep.exists():
        rule = dep.read_text().replace('\\\n', ' ').split(':', 1)
        if len(rule) == 2:
            inputs = [Path(__file__), src] + [Path(p) for p in shlex.split(rule[1])]
            if not changed(obj, inputs):
                return obj
    print('Compiling', src, flush=True)
    subprocess.run([CXX, *FLAGS, '-MMD', '-MF', dep, '-c', src, '-o', obj], check=True)
    return obj


def compile_resources():
    obj = OBJ / 'Keyfall-res.o'
    inputs = [Path(__file__), Path('Resources/Info.plist'),
              WIN / 'Keyfall.rc', WIN / 'Keyfall.manifest', WIN / 'Keyfall.ico']
    if changed(obj, inputs):
        (OBJ / 'keyfall-version.h').write_text(
            f'#define KEYFALL_BUILD {FULL.replace(".", ",")}\n'
            f'#define KEYFALL_VERSION "{VERSION}"\n')
        cpu = 'amd64' if ARCH == 'x64' else 'arm64'
        manifest = (WIN / 'Keyfall.manifest').read_text(encoding='utf-8')
        (OBJ / 'Keyfall-target.manifest').write_text(
            manifest.replace('@CPU@', cpu).replace('@VERSION@', FULL), encoding='utf-8')
        subprocess.run([WINDRES, '-I', WIN, '-I', OBJ,
                        '-i', WIN / 'Keyfall.rc', '-o', obj], check=True)
    return obj


def build_exe():
    OBJ.mkdir(exist_ok=True, parents=True)
    sources = sorted(WIN.glob('*.cpp'))
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        objects = list(pool.map(compile_one, sources))
    objects.append(compile_resources())
    exe = OBJ / 'Keyfall.exe'
    if changed(exe, objects + [WIN]):
        subprocess.run([CXX, *FLAGS, '-municode', '-mwindows', *objects,
                        *LIBS, '-s', '-o', exe], check=True)
    verify_machine(exe)
    return exe


def stage(exe):
    # This allowlist is shared by the ZIP, NSIS installer and uninstaller.
    files = {Path('Keyfall.exe'): exe}
    for path in ('Resources/Glimmer.mid', 'Resources/Nocturne.mid',
                 'Resources/Banks/MuseScore_General_License.md'):
        files[Path(path)] = Path(path)
    for bank in '00 00b 01 02 03 04 05 06 07 08 09 10 11 13 14 16'.split():
        path = Path(f'Resources/Banks/GM{bank}.sf2')
        files[path] = path
    for lic in ('nlohmann-LICENSE.txt', 'TinySoundFont-LICENSE.txt'):
        files[Path('Licenses') / lic] = WIN / 'vendor' / lic
    preset = ROOT / 'Examples' / '暮紫底栏.json'
    if preset.is_file():
        files[Path(preset.name)] = preset
    help_file = BUILD / '使用说明.txt'
    # Windows Notepad on older builds needs a UTF-8 BOM and CRLF.
    help_file.write_bytes((WIN / help_file.name).read_text(encoding='utf-8')
                          .replace('@VERSION@', VERSION)
                          .replace('@ARCH@', 'ARM64' if ARCH == 'arm64' else 'x64')
                          .replace('\n', '\r\n').encode('utf-8-sig'))
    files[Path(help_file.name)] = help_file
    for name, src in files.items():
        dest = APP / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        if not src.stat().st_size:
            raise RuntimeError(f'Empty resource: {src}')
        if changed(dest, [src]) or src.stat().st_size != dest.stat().st_size:
            shutil.copyfile(src, dest)
    verify_machine(APP / 'Keyfall.exe')
    print('Staged', ROOT / APP / 'Keyfall.exe', flush=True)
    return list(files)


def portable(files):
    out = BUILD / (NAME + '.zip')
    with zipfile.ZipFile(out, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=5) as z:
        for path in files:
            z.write(APP / path, Path(APP.name) / path)
    with zipfile.ZipFile(out) as z:
        bad = z.testzip()
        if bad:
            raise RuntimeError(f'Corrupt archive member: {bad}')
    return out


def installer(files):
    out = BUILD / (NAME + '-Setup.exe')
    install = ['!macro InstallFiles']
    remove = ['!macro RemoveFiles']
    folders = sorted(set(p.parent for p in files))
    for folder in folders:
        dest = '$INSTDIR' if folder == Path('.') else '$INSTDIR\\' + str(folder).replace('/', '\\')
        install.append(f'  SetOutPath "{dest}"')
        for path in files:
            if path.parent != folder:
                continue
            install.append(f'  File "{APP / path}"')
            if path != Path('Keyfall.exe'):
                remove.append(f'  Delete "{dest}\\{path.name}"')
    for folder in reversed(folders):
        if folder != Path('.'):
            remove.append('  RMDir "$INSTDIR\\' + str(folder).replace('/', '\\') + '"')
    lines = install + ['!macroend'] + remove + ['!macroend', '']
    (BUILD / 'files.nsh').write_text('\n'.join(lines), encoding='utf-8-sig')
    size = sum((APP / p).stat().st_size for p in files)
    nsis = TOOLS / 'nsis/bin/makensis'
    env = os.environ.copy()
    if nsis.is_file():
        env['NSISDIR'] = str(ROOT / TOOLS / 'nsis/share/nsis')
    else:
        nsis = 'makensis'
    subprocess.run([nsis, '-NOCD', '-INPUTCHARSET', 'UTF8', '-V3',
                    f'-DARCH={ARCH}', f'-DFILES={BUILD}/files.nsh',
                    f'-DVERSION={VERSION}', f'-DBUILD={FULL}', f'-DOUTPUT={out}',
                    f'-DSIZE={(size+1023)//1024}', WIN / 'installer.nsi'], env=env, check=True)
    return out


def publish(src):
    digest = hashlib.sha256()
    with src.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            digest.update(block)
    path = DIST / src.name
    src.replace(path)
    (DIST / (src.name + '.sha256')).write_text(f'{digest.hexdigest()}  {src.name}\n')
    print(f'{path.resolve()} ({path.stat().st_size:,} bytes)')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--arch', choices=('x64', 'arm64'), default='x64')
    parser.add_argument('--build-only', action='store_true', help='Stage the app without creating release archives')
    args = parser.parse_args()
    configure(args.arch)
    files = stage(build_exe())
    if not args.build_only:
        DIST.mkdir(exist_ok=True)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            archive = pool.submit(portable, files)
            setup = installer(files)
            publish(archive.result())
            publish(setup)


if __name__ == '__main__':
    main()
