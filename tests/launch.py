"""Start the official client with disposable data, on its own X display or Windows desktop."""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import select
import shutil
import signal
import subprocess as sp
import sys
import tempfile
import time
import zipfile
import zlib

import gestures

ROOT = Path(__file__).resolve().parents[1]
LOVELY = 'ccfed59e4d245b7802c684fc86708e0a937f584d6e07d1ecc11e8eae22f9fc1a'
sys.path.insert(0, str(ROOT / 'tests/packages'))
from install import install

# What stands in the package folder for each case of routes P, A, H, R, E, F, G, N and Z: the scripted package's behaviour at
# each start, None for the real one, nothing if there is no package.
PACKAGES = dict(P=dict(Live=None, Kill=None, Step=None, Silent=['silent'], Half=['half'], Long=['long'], Exit=['exit', 'exit', 'exit', 'ready'],
                       Quit=['ready'], Crash=['ready']),
                A=dict.fromkeys(('Walk', 'Step', 'Sale', 'Empty', 'Stakes', 'Cut', 'Link', 'Challenge', 'Endless')) |
                dict.fromkeys(('Refuse', 'Break', 'Order', 'HangPage', 'HangAsk', 'Move', 'Pass'), ['driven']),
                H=dict.fromkeys(('Game', 'Each', 'Midas', 'Vampire', 'Dna', 'House', 'Psychic', 'Heart', 'Off', 'Sort')) |
                dict.fromkeys(('Player', 'Step', 'Hurry', 'Turns'), ['driven']),
                R=dict.fromkeys(('Whole', 'Menu', 'Quit', 'Kill', 'Cut', 'Broken', 'Poison', 'Loaded', 'OffPack', 'With', 'Trade', 'Between')) |
                dict.fromkeys(('Fatal', 'Follow'), ['driven']),
                E=dict.fromkeys(('Ends', 'Twins', 'Order', 'Hidden', 'Reasons', 'Unclear', 'Guard', 'Look', 'Marks', 'Sizes', *(
                    f'{name}{speed}' for name in ('Redeem', 'Use', 'Boss', 'Sell', 'Item', 'Moves') for speed in (1, 4))), ['driven']),
                F=dict.fromkeys(('Play', 'Loss', 'Drop', 'Deep', 'White', 'Locked', 'Amid')) | dict(Begin=['silent']) |
                dict.fromkeys(('Cuts1', 'Cuts4', 'Keys', 'Away', 'Wait', 'Fault', 'Unclear', 'Unlock', 'Gaps', 'Win', 'Look', 'Results',
                               'Revise', 'Limit', 'Minute', 'Halt', 'Strategy', 'Show'), ['driven']),
                G=dict.fromkeys(('Ends', 'Types', 'Kill', 'Profile', 'Fault', 'Look', 'Delete', 'Old')) |
                dict.fromkeys(('Steps', 'Actions'), ['driven']),
                N=dict.fromkeys(('Play',)) |
                dict.fromkeys(('Count', 'Last', 'Page', 'Wipe', 'Early', 'Decks', 'Kill', 'Ask', 'Away', 'Fault', 'Files', 'Notices', 'Look'), ['driven']),
                Z=dict.fromkeys(('Gold', 'Long', 'Quick', 'Joint')))


def play(window, steps, env):
    args = ['windowfocus', window]
    for op, *x in steps:
        if op == 'focus':
            target = window
            if x[0] == 'root':
                root = sp.check_output(['xwininfo', '-root'], env=dict(env, LC_ALL='C'), text=True)
                target = root.split('Window id: ')[1].split()[0]
            args += ['windowfocus', target]
        elif op == 'move':
            args += ['mousemove', '--window', window, *(str(round(v)) for v in x)]
        else:
            args += [{'down': 'mousedown', 'up': 'mouseup'}.get(op, op), str(x[0])]
    sp.run(['xdotool', *args], check=True, env=env)


def window_input(home, event, number, env):
    env = dict(env, DISPLAY=event['DISPLAY'], XAUTHORITY=event['XAUTHORITY'])
    window = sp.check_output(['xdotool', 'search', '--onlyvisible', '--name', 'Balatro'], env=env, text=True).splitlines()[0]
    if event.get('step'):
        play(window, gestures.step(event), env)
        (home / 'evidence' / f'done{number}').touch()
        return
    if number == 1 and 'x' not in event:
        play(window, gestures.EXPAND, env)
    prefix = home / 'evidence' / f'window{number}'
    quick = event.get('action') == 'quick'
    if not quick and event['choice'] != '4x':
        sp.run(['import', '-window', window, f'{prefix}-before.png'], check=True, env=env)
    play(window, gestures.gesture(event, number), env)
    if not quick:
        time.sleep(.12)
    if not quick and event['choice'] != 'discard':
        sp.run(['import', '-window', window, f'{prefix}-after.png'], check=True, env=env)
    if 'action' in event:
        (home / 'evidence' / f'done{number}').touch()
    if event['choice'] == 'restore':
        (home / 'evidence' / 'captured').touch()


def below(root):
    """Every process under this one."""
    parents = {}
    for stat in Path('/proc').glob('[0-9]*/stat'):
        try:
            parents[int(stat.parent.name)] = int(stat.read_text().rpartition(')')[2].split()[1])
        except OSError:
            continue
    found, new = [], {root}
    while new:
        new = {pid for pid, parent in parents.items() if parent in new}
        found += sorted(new)
    return found


def watch(home, event, number, root, handles):
    """Notes the package's processes, to be looked for once the game has gone. May end the package or the game by force."""
    ev = home / 'evidence'
    game = next(pid for pid in below(root) if os.readlink(f'/proc/{pid}/exe').endswith('/love'))
    rows = []
    for pid in below(game):
        if pid not in handles:
            handles[pid] = os.pidfd_open(pid)
        rows.append((pid, Path(f'/proc/{pid}/cmdline').read_bytes().replace(b'\0', b' ').decode(errors='replace').strip()))
    (ev / f'processes{number}.json').write_text(json.dumps(rows, ensure_ascii=False))
    if event['watch'] == 'package':
        for pid, command in rows:
            if 'python' in command:
                os.kill(pid, signal.SIGKILL)
    if event['watch'] == 'kill':
        (ev / 'killed').touch()
        os.kill(game, signal.SIGKILL)
    (ev / f'done{number}').touch()


def left(handles):
    """Those still there five seconds after the game, and how long the others took."""
    start, alive = time.monotonic(), []
    for pid, handle in handles.items():
        if not select.select([handle], [], [], max(0, 5 - (time.monotonic() - start)))[0]:
            alive.append(pid)
        os.close(handle)
    return dict(watched=len(handles), left=alive, seconds=round(time.monotonic() - start, 3))


def launch(args, case):
    route, mode, fps = case.split('-')
    cache = args.cache.resolve()
    home = Path(tempfile.mkdtemp(prefix=case+'-', dir=args.runs.resolve()))
    ev = home / 'evidence'
    ev.mkdir()
    if args.lovely:
        # A folder that the system's own code page may not be able to name, as with many user names.
        data = home / '游戏 数据'
        profile = data / 'Balatro'
        mods = profile / 'Mods'
    else:
        data = home / '.local/share'
        profile = data / 'love/Balatro'
        mods = data / 'love/Mods'
    profile.mkdir(parents=True)
    native = 2 if route in ('X', 'W', 'B') or mode == 'Q' else 1
    settings = profile / 'settings.jkr'
    if args.restart:
        shutil.copyfile(args.restart, settings)
        if route == 'B':
            for name in ('jimbopilot-mode', 'jimbopilot-layout', 'jimbopilot-modes'):
                preference = args.restart.with_name(name)
                if preference.exists():
                    shutil.copyfile(preference, profile / name)
    else:
        cfg = ('return {language="zh_CN", GAMESPEED=%d, tutorial_complete=true, crashreports=false, '
               'WINDOW={screenmode="Windowed",vsync=0,selected_display=1,DISPLAYS={[1]={screen_res={w=960,h=540}}}},'
               'SOUND={volume=0,music_volume=0,game_sounds_volume=0}}') % native
        settings.write_bytes(zlib.compress(cfg.encode(), wbits=-15))
    if args.resume:
        # All the earlier client left behind, but for the package. Each run installs its own.
        before = args.resume / profile.relative_to(home)
        shutil.copytree(before, profile, dirs_exist_ok=True,
                        ignore=lambda folder, _: {before: {'Mods'}, before / 'JimboPilot': {'packages', 'package.log'}}.get(Path(folder), ()))
    shutil.copytree(cache / 'smods', mods / 'smods')
    if mode not in ('R', 'Bare'):
        shutil.copytree(ROOT / 'JimboPilot', mods / 'JimboPilot')
    # Mount diagnostics only after the isolated loader has finished resolving
    # and loading mods. The player mod is copied verbatim, with no test IDs.
    shutil.copytree(ROOT / 'tests/client', home / 'probe')
    loader = mods / 'smods/src/preflight/loader.lua'
    source = loader.read_text()
    anchor = 'SMODS.booted = true'
    if source.count(anchor) != 1:
        raise ValueError('Unexpected Steamodded boot sequence')
    driver = {'B': 'blind', 'S': 'step', 'Y': 'consume', 'D': 'shop', 'C': 'round', 'O': 'reorder', 'J': 'joint', 'K': 'pack',
              'P': 'package', 'V': 'page', **dict.fromkeys('AHREFGNZ', 'advice')}.get(route, 'main')
    if mode in ('Bare', 'With'):
        driver = 'bare'
    probes = ['desktop', driver] if args.lovely else [driver]
    loader.write_text(source.replace(anchor, anchor + ''.join(f"\n    dofile(os.getenv('HOME')..'/probe/{name}.lua')" for name in probes)))
    if route == 'U' or (route == 'B' and mode == 'U'):
        shutil.copytree(ROOT / 'tests/extra', mods / 'ExtraHand')
    shutil.copy2(__file__, ev)
    trial = dict(route=route, mode=mode, fps=int(fps), seed=args.seed, native=native, limit=args.limit, decks=args.decks)
    package = mode in PACKAGES.get(route, ())
    notes = dict(trial, jobs=args.jobs, load=os.getloadavg())
    if args.lovely:
        if package:
            notes.update(build=args.build, script=PACKAGES[route][mode])
        return windows(args, home, notes)
    (ev / 'trial.json').write_text(json.dumps(notes))
    if package:
        install(args.build, profile, PACKAGES[route][mode])
    love = cache / 'squashfs-root'
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(data), XDG_CONFIG_HOME=str(home / 'config'),
               XDG_CACHE_HOME=str(home / 'cache'), XDG_RUNTIME_DIR=str(home), SDL_VIDEODRIVER='x11',
               ALSOFT_DRIVERS='null', LP_NUM_THREADS='2', **{'PROBE_'+k.upper():str(v) for k,v in trial.items()})
    screen = '1680x960x24' if route in ('W', 'B') else '1024x768x24'
    cmd = ['xvfb-run','-a','-s',f'-screen 0 {screen} -nolisten tcp','env',
           'LD_LIBRARY_PATH='+str(love / 'lib'), 'LD_PRELOAD='+str(cache / 'liblovely.so'),
           str(love / 'bin/love'), str(args.game.resolve())]
    print('launch', home.name, flush=True)
    with (ev / 'client.log').open('w') as log:
        p = sp.Popen(cmd, cwd=home, env=env, stdout=log, stderr=sp.STDOUT, start_new_session=True)
        number = 1
        handles = {}
        deadline = time.monotonic()+args.limit
        try:
            while p.poll() is None and time.monotonic() < deadline:
                path = ev / f'click{number}'
                if path.exists() and path.stat().st_size:
                    event = json.loads(path.read_text())
                    if 'watch' in event:
                        watch(home, event, number, p.pid, handles)
                    else:
                        window_input(home, event, number, env)
                    number += 1
                with (ev / 'client.log').open('rb') as reader:
                    reader.seek(max(0,os.fstat(reader.fileno()).st_size-6000))
                    if b'Oops! The game crashed' in reader.read():
                        break
                time.sleep(.08)
        finally:
            if p.poll() is None:
                os.killpg(p.pid, signal.SIGTERM)
                p.wait()
    return verdict(home, p.returncode, left(handles))


def verdict(home, code, gone):
    """An ended game leaves no process of its package, whether it was closed or killed."""
    ev = home / 'evidence'
    result = (ev/'result').read_text(encoding='utf-8').strip() if (ev/'result').exists() else 'aborted'
    (ev / 'left.json').write_text(json.dumps(gone))
    print(home.name, code, result[:300], *([gone] if gone['watched'] else []), flush=True)
    return result == 'ok' and not gone['left'] and (code == 0 or (ev / 'killed').exists())


def windows(args, home, notes):
    """The same case on a Windows desktop of its own. This side prepares, tests/desktop.py runs there."""
    def native(path):
        return sp.check_output(['wslpath', '-w', str(path)], text=True).strip()
    game = home / 'game'
    game.mkdir()
    for name in ('Balatro.exe', 'OpenAL32.dll', 'SDL2.dll', 'love.dll', 'lua51.dll', 'mpg123.dll', 'msvcp120.dll', 'msvcr120.dll'):
        shutil.copyfile(args.game / name, game / name)
    with zipfile.ZipFile(args.lovely) as z:
        z.extract('version.dll', game)
    if hashlib.sha256((game / 'version.dll').read_bytes()).hexdigest() != LOVELY:
        raise ValueError('Not the Lovely library these tests were made with')
    (home / 'evidence/trial.json').write_text(json.dumps(notes, ensure_ascii=False), encoding='utf-8')
    print('launch', home.name, flush=True)
    with (home / 'evidence/host.log').open('w') as log:
        code = sp.run([args.python, '-I', '-B', native(ROOT / 'tests/desktop.py')], cwd=home, stdout=log, stderr=sp.STDOUT).returncode
    ended = home / 'evidence/ended.json'
    if not ended.exists():
        print(home.name, 'host failed', code, flush=True)
        return False
    ended = json.loads(ended.read_text())
    return verdict(home, ended['code'], ended['gone'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cases', nargs='+', help='route-mode-FPS, e.g. M-R-24 L-4-12')
    parser.add_argument('--jobs', type=int, default=2)
    parser.add_argument('--seed', default='P2PILOT')
    parser.add_argument('--decks', default='', help='for Z-Long and Z-Quick the decks in their order, e.g. b_red,b_blue; each is one run')
    parser.add_argument('--limit', type=float, default=250, help='seconds a client may run; long routes need more')
    parser.add_argument('--game', type=Path, required=True, help='the game archive; for Windows the folder with Balatro.exe')
    parser.add_argument('--cache', type=Path, required=True)
    parser.add_argument('--runs', type=Path, required=True)
    parser.add_argument('--restart', type=Path, help='settings.jkr from an earlier isolated run')
    parser.add_argument('--resume', type=Path, help='an earlier isolated run, whose game data this one goes on with')
    parser.add_argument('--build', help='the inference package for the client\'s system, in its own spelling; for routes P, A, H, R, E, F, G, N and Z')
    parser.add_argument('--lovely', type=Path, help='the Lovely archive for Windows; runs the Windows client from WSL')
    parser.add_argument('--python', help='the Windows Python, as WSL names it')
    args = parser.parse_args()
    if not (args.game / 'Balatro.exe' if args.lovely else args.game).is_file() or '1503a' not in (args.cache / 'smods/version.lua').read_text():
        parser.error('Need the game archive and matching Steamodded')
    if args.lovely and not args.python:
        parser.error('--lovely needs --python')
    if not args.build and any(c.split('-')[1] in PACKAGES.get(c.split('-')[0], ()) for c in args.cases):
        parser.error('Routes P, A, H, R, E, F, G, N and Z need --build')
    if not args.decks and any(c.startswith(('Z-Long-', 'Z-Quick-')) for c in args.cases):
        parser.error('Z-Long and Z-Quick need --decks')
    args.runs.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        results = list(pool.map(lambda case: launch(args, case), args.cases))
    raise SystemExit(0 if all(results) else 1)


if __name__ == '__main__':
    main()
