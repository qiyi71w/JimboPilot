"""Put the inference package into a game data folder, or the scripted one in its place. Run with the Python of the system it is for.

The inference package is only linked, never written to: a junction on Windows, a symbolic link elsewhere.
"""
import argparse
import json
from pathlib import Path
import shutil
import sys

HERE = Path(__file__).resolve().parent


def link(target, at):
    if sys.platform == 'win32':
        import _winapi
        _winapi.CreateJunction(str(target), str(at))
    else:
        at.symlink_to(target, target_is_directory=True)


def install(build, data, script=None, **changes):
    """`data` is the game's own folder. With a `script` the package is the fake one, run by the interpreter of the real one;
    `changes` go into its manifest."""
    build = Path(build).resolve(strict=True)
    manifest = json.loads((build / 'manifest.json').read_bytes())
    folder = Path(data) / 'JimboPilot/packages' / manifest['package']
    folder.parent.mkdir(parents=True, exist_ok=True)
    if script is None:
        link(build, folder)
        return folder
    folder.mkdir()
    link(build, folder / 'build')
    interpreter, *flags, _ = manifest['entry']
    manifest.update(entry=['build/' + interpreter, *flags, 'fake.py'])
    manifest.update(changes)
    (folder / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    shutil.copyfile(HERE / 'fake.py', folder / 'fake.py')
    (folder / 'script.json').write_text(json.dumps(script), encoding='utf-8')
    return folder


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', type=Path, required=True, help='the inference package for this system')
    parser.add_argument('--data', type=Path, required=True, help="the game's data folder, which holds its settings")
    parser.add_argument('--script', type=json.loads, help='JSON list for the scripted package, to be used instead')
    args = parser.parse_args()
    print(install(args.build, args.data, args.script))
