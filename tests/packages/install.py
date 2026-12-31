"""Put a test package into a game data folder. Run with the Python of the system it is for.

The build is only linked, never written to: a junction on Windows, a symbolic link elsewhere.
"""
import argparse
import json
from pathlib import Path
import shutil
import sys

HERE = Path(__file__).resolve().parent
NAME = 'p4a8-dev1-counts'


def install(build, data, script=None, **changes):
    """`data` is the game's own folder. With a `script` the package is the fake one; `changes` go into its manifest."""
    folder = Path(data) / 'JimboPilot/packages' / NAME
    folder.mkdir(parents=True)
    build = Path(build).resolve(strict=True)
    if sys.platform == 'win32':
        import _winapi
        _winapi.CreateJunction(str(build), str(folder / 'build'))
    else:
        (folder / 'build').symlink_to(build, target_is_directory=True)
    program = 'adapter.py' if script is None else 'fake.py'
    manifest = json.loads((build / 'manifest.json').read_bytes())
    interpreter, *flags, _ = manifest['entry']
    manifest.update(package=NAME, entry=['build/' + interpreter, *flags, program])
    manifest.update(changes)
    (folder / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    shutil.copyfile(HERE / program, folder / program)
    if script is not None:
        (folder / 'script.json').write_text(json.dumps(script), encoding='utf-8')
    return folder


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', type=Path, required=True, help='build 04 for this system')
    parser.add_argument('--data', type=Path, required=True, help="the game's data folder, which holds its settings")
    parser.add_argument('--script', type=json.loads, help='JSON list for the scripted package instead of the adapter')
    args = parser.parse_args()
    print(install(args.build, args.data, args.script))
