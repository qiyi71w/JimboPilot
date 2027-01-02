"""Build the pipe library for this system and put it into the mod. Run with the Python of the system it is for."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys

HERE = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target-dir', type=Path, required=True, help='Cargo output, outside the repository')
    parser.add_argument('--cargo', default='cargo')
    args = parser.parse_args()
    windows = sys.platform == 'win32'
    # Players need no separate C runtime on Windows.
    env = dict(os.environ, RUSTFLAGS='-C target-feature=+crt-static') if windows else None
    sp.run([args.cargo, 'build', '--release', '--locked', '--manifest-path', str(HERE / 'Cargo.toml'),
            '--target-dir', str(args.target_dir)], check=True, env=env)
    name = 'jimbopilot_pipe.dll' if windows else 'libjimbopilot_pipe.so'
    out = HERE.parent / 'JimboPilot/bin'
    out.mkdir(exist_ok=True)
    print(shutil.copy2(args.target_dir / 'release' / name, out / name))


if __name__ == '__main__':
    main()
