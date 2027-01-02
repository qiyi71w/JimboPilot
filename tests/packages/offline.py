"""Run the mod's own bridge and package life in LuaJIT, without the game. Run with the Python of the system it is for.

replay   every recorded request through the bridge, compared with the package's answers without it and with those on record
resume   the same, then the counts taken at random pages and given to a new process, against those of the unbroken run
messages a record of messages and answers, sent through the bridge
faults   what the client says and does about missing, wrong and failing packages, with the scripted one
"""
import argparse
import ctypes as C
import json
import os
from pathlib import Path
import random
import shutil
import signal
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
from install import install
import samples


class Lua:
    def __init__(self, library):
        self.lib = lib = C.CDLL(str(library))
        lib.luaL_newstate.restype = C.c_void_p
        lib.lua_tolstring.restype = C.c_char_p
        lib.lua_tolstring.argtypes = [C.c_void_p, C.c_int, C.c_void_p]
        lib.luaL_loadbuffer.argtypes = [C.c_void_p, C.c_char_p, C.c_size_t, C.c_char_p]
        lib.lua_pcall.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int]
        lib.lua_pushstring.argtypes = [C.c_void_p, C.c_char_p]
        for f in (lib.luaL_openlibs, lib.lua_close):
            f.argtypes = [C.c_void_p]

    def run(self, script, *args):
        """A script with these strings, in the current folder. A bare name is one of this folder."""
        s = self.lib.luaL_newstate()
        self.lib.luaL_openlibs(s)
        script = HERE / script
        code = script.read_bytes()
        failed = self.lib.luaL_loadbuffer(s, code, len(code), b'@' + script.name.encode())
        if not failed:
            for x in args:
                self.lib.lua_pushstring(s, str(x).encode())
            failed = self.lib.lua_pcall(s, len(args), 0, 0)
        message = self.lib.lua_tolstring(s, -1, None).decode(errors='replace') if failed else None
        self.lib.lua_close(s)
        return message


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('part', choices=('replay', 'resume', 'messages', 'faults'))
    parser.add_argument('--luajit', type=Path, required=True, help='libluajit-5.1.so.2, or lua51.dll of the game')
    parser.add_argument('--json', type=Path, required=True, help="Steamodded's libs/json/json.lua")
    parser.add_argument('--build', type=Path, required=True, help='the inference package for this system')
    parser.add_argument('--samples', type=Path, help='folder with requests.jsonl and answers.jsonl, or for messages the file')
    parser.add_argument('--run', type=Path, required=True, help='a new folder outside the repository')
    parser.add_argument('--restarts', type=int, default=12)
    parser.add_argument('--seed', type=int, default=1)
    args = parser.parse_args()
    for name in ('luajit', 'json', 'build', 'samples', 'run'):
        if getattr(args, name):
            setattr(args, name, getattr(args, name).resolve())
    if os.name != 'nt':
        # As in the game: writing to a package that has gone would end the process.
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    args.run.mkdir(parents=True)
    lua = Lua(args.luajit)

    def folder(name):
        data = args.run / name / '游戏 数据'
        shutil.copytree(HERE.parents[1] / 'JimboPilot', data / 'Mods/JimboPilot')
        shutil.copyfile(args.json, data / 'json.lua')
        os.chdir(data)
        return data

    failures = 0
    if args.part == 'faults':
        manifests = dict(protocol=2, platform='other-x64', package='other', engine='0', sha256='0', inputs=1)
        cases = [('missing', None, {}), ('library', ['ready'], {}), ('unreadable', ['ready'], {})]
        cases += [('manifest', ['ready'], {k: v}) for k, v in manifests.items()]
        cases += [('refused', [f'{k}={json.dumps(v)}'], {}) for k, v in dict(manifests, v=2, capabilities=['visible-v2', 'targets']).items()]
        cases += [('failing', [act], {}) for act in ('half', 'silent', 'long', 'exit')]
        cases += [('absent', ['ready'], dict(entry=['build/none'])), ('scope', ['ready'], {}), ('order', ['flood', 'ready'], {}),
                  ('spaced', ['ready'], {}), ('gone', ['drop', 'ready'], {})]
        for number, (case, script, changes) in enumerate(cases, 1):
            data = folder(f'{number:02} {case}')
            if script:
                package = install(args.build, data, script, **changes)
                if case == 'library':
                    shutil.rmtree(data / 'Mods/JimboPilot/bin')
                elif case == 'unreadable':
                    (package / 'manifest.json').write_text('{"package":')
            detail = next(iter(changes), None) or (script or [''])[0].partition('=')[0]
            message = lua.run('offline.lua', data.as_posix(), case, detail)
            failures += message is not None
            print('FAILED' if message else 'ok', case, detail, message or '', flush=True)
    elif args.part == 'messages':
        data = folder(args.part)
        install(args.build, data)
        samples.script(args.samples, data / 'messages.tsv')
        message = lua.run('offline.lua', data.as_posix(), args.part, '')
        print(message or 'messages: all sent')
        failures = message is not None or not samples.compare(args.samples, data / 'answers.jsonl')
    else:
        data = folder(args.part)
        install(args.build, data)
        samples.write(args.samples / 'requests.jsonl', data / 'pages.tsv')
        pages = (data / 'pages.tsv').read_text(encoding='utf-8').splitlines()
        games = [row.partition('\t')[0] for row in pages]
        # Somewhere inside a run, with pages before and after.
        inside = [i for i in range(1, len(games) - 1) if games[i - 1] == games[i] == games[i + 1]]
        picks = sorted(random.Random(args.seed).sample(inside, args.restarts)) if args.part == 'resume' else []
        samples.direct(args.build, data / 'pages.tsv', data / 'direct.jsonl')
        message = lua.run('offline.lua', data.as_posix(), args.part, ' '.join(str(i + 1) for i in picks))
        print(message or f'{args.part}: {len(pages)} pages, new processes at {picks}')
        failures = message is not None or not samples.check(data / 'direct.jsonl', args.samples / 'answers.jsonl', data / 'answers.jsonl')
    raise SystemExit(bool(failures))


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    main()
