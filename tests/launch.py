"""Start the official client with disposable data, on its own X display."""
import argparse
import concurrent.futures
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess as sp
import tempfile
import time
import zlib

ROOT = Path(__file__).resolve().parents[1]


def window_input(home, event, number, env):
    env = dict(env, DISPLAY=event['DISPLAY'], XAUTHORITY=event['XAUTHORITY'])
    window = sp.check_output(['xdotool', 'search', '--onlyvisible', '--name', 'Balatro'], env=env).splitlines()[0]
    if 'x' in event:
        x, y = round(event['x']), round(event['y'])
    else:
        # The speed routes use a 640×360 window and start in compact mode.
        if number == 1:
            sp.run(['xdotool', 'windowfocus', window, 'mousemove', '--window', window, '616', '117',
                    'click', '1', 'sleep', '.35'], check=True, env=env)
        x = {'1': 547, '4': 575, 'native': 610}[str(event['choice'])]
        y = 222
    prefix = home / 'evidence' / f'window{number}'
    if event.get('step'):
        action = event['action']
        args = ['windowfocus', window]
        if action == 'focus':
            root = sp.check_output(['xwininfo', '-root'], env=dict(env, LC_ALL='C'), text=True)
            screen = root.split('Window id: ')[1].split()[0]
            args += ['windowfocus', screen, 'sleep', '.8', 'windowfocus', window]
        elif action == 'key':
            args += ['keydown', event['choice'], 'sleep', str(event['hold']), 'keyup', event['choice']]
        else:
            args += ['mousemove', '--window', window, str(x), str(y), 'sleep', '.3']
            button = '3' if action == 'right' else '1'
            if action != 'hover':
                args += ['mousedown', button]
                if action == 'drag':
                    args += ['sleep', '.35', 'mousemove', '--window', window,
                             str(round(event['toX'])), str(round(event['toY'])), 'sleep', '.4']
                elif action != 'tap':
                    args += ['sleep', '.18']
                args += ['mouseup', button]
        sp.run(['xdotool', *args], check=True, env=env)
        (home / 'evidence' / f'done{number}').touch()
        return
    # The one-card draw is shorter than a full-window PNG encode on some hosts.
    quick = event.get('action') == 'quick'
    if not quick and event['choice'] != '4x':
        sp.run(['import', '-window', window, f'{prefix}-before.png'], check=True, env=env)
    table = event['choice'] in ('blind', 'card', 'discard') or 'action' in event
    if event.get('action') == 'key':
        args = ['keydown', event['choice'], 'sleep', str(event['hold']), 'keyup', event['choice']]
    elif event.get('action') in ('menu', 'blur'):
        args = ['mousemove', '--window', window, str(x), str(y), 'sleep', '.20', 'mousedown', '1', 'sleep', '.35']
        if event['action'] == 'menu':
            args += ['key', 'Escape', 'sleep', '.55', 'mouseup', '1']
        else:
            screen = sp.check_output(['xwininfo', '-root'], env=env, text=True).split('Window id: ')[1].split()[0]
            args += ['windowfocus', screen, 'sleep', '.55', 'mouseup', '1', 'sleep', '.20', 'windowfocus', window]
    elif event.get('action') == 'hover':
        args = ['mousemove', '--window', window, str(x), str(y), 'sleep', '.55']
    else:
        button = {'right': '3', 'larger': '4', 'smaller': '5'}.get(event.get('action'), '1')
        args = ['mousemove', '--window', window, str(x), str(y), 'sleep', '.20' if table and not quick else '0',
                'mousedown', button]
        if event.get('action') == 'drag':
            args += ['sleep', '.35', 'mousemove', '--window', window, str(round(event['toX'])), str(round(event['toY'])), 'sleep', '.35']
        elif not quick:
            args += ['sleep', '.12']
        args += ['mouseup', button]
    sp.run(['xdotool', 'windowfocus', window, *args], check=True, env=env)
    if not quick:
        time.sleep(.12)
    if not quick and event['choice'] != 'discard':
        sp.run(['import', '-window', window, f'{prefix}-after.png'], check=True, env=env)
    if 'action' in event:
        (home / 'evidence' / f'done{number}').touch()
    if event['choice'] == 'restore':
        (home / 'evidence' / 'captured').touch()


def launch(args, case):
    route, mode, fps = case.split('-')
    cache = args.cache.resolve()
    love = cache / 'squashfs-root'
    home = Path(tempfile.mkdtemp(prefix=case+'-', dir=args.runs.resolve()))
    ev = home / 'evidence'
    ev.mkdir()
    data = home / '.local/share'
    mods = data / 'love/Mods'
    profile = data / 'love/Balatro'
    profile.mkdir(parents=True)
    native = 2 if route in ('X', 'W', 'B') or mode == 'Q' else 1
    settings = profile / 'settings.jkr'
    if args.restart:
        shutil.copyfile(args.restart, settings)
        if route == 'B':
            for name in ('jimbopilot-mode', 'jimbopilot-layout'):
                preference = args.restart.with_name(name)
                if preference.exists():
                    shutil.copyfile(preference, profile / name)
    else:
        cfg = ('return {language="zh_CN", GAMESPEED=%d, tutorial_complete=true, crashreports=false, '
               'WINDOW={screenmode="Windowed",vsync=0,selected_display=1,DISPLAYS={[1]={screen_res={w=960,h=540}}}},'
               'SOUND={volume=0,music_volume=0,game_sounds_volume=0}}') % native
        settings.write_bytes(zlib.compress(cfg.encode(), wbits=-15))
    shutil.copytree(cache / 'smods', mods / 'smods')
    if mode != 'R':
        shutil.copytree(ROOT / 'JimboPilot', mods / 'JimboPilot')
    # Mount diagnostics only after the isolated loader has finished resolving
    # and loading mods. The player mod is copied verbatim, with no test IDs.
    shutil.copytree(ROOT / 'tests/client', home / 'probe')
    loader = mods / 'smods/src/preflight/loader.lua'
    source = loader.read_text()
    anchor = 'SMODS.booted = true'
    if source.count(anchor) != 1:
        raise ValueError('Unexpected Steamodded boot sequence')
    driver = {'B': 'blind', 'S': 'step', 'Y': 'consume', 'D': 'shop', 'C': 'round', 'O': 'reorder', 'J': 'joint', 'K': 'pack', 'P': 'page'}.get(route, 'main')
    loader.write_text(source.replace(anchor, anchor + f"\n    dofile(os.getenv('HOME')..'/probe/{driver}.lua')"))
    if route == 'U' or (route == 'B' and mode == 'U'):
        shutil.copytree(ROOT / 'tests/extra', mods / 'ExtraHand')
    shutil.copy2(__file__, ev)
    trial = dict(route=route, mode=mode, fps=int(fps), seed=args.seed, native=native)
    (ev / 'trial.json').write_text(json.dumps(dict(trial, jobs=args.jobs, load=os.getloadavg())))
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
        deadline = time.monotonic()+250
        try:
            while p.poll() is None and time.monotonic() < deadline:
                path = ev / f'click{number}'
                if path.exists() and path.stat().st_size:
                    window_input(home, json.loads(path.read_text()), number, env)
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
    result = (ev/'result').read_text().strip() if (ev/'result').exists() else 'aborted'
    print(home.name, p.returncode, result[:300], flush=True)
    return result == 'ok' and p.returncode == 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cases', nargs='+', help='route-mode-FPS, e.g. M-R-24 L-4-12')
    parser.add_argument('--jobs', type=int, default=2)
    parser.add_argument('--seed', default='P2PILOT')
    parser.add_argument('--game', type=Path, required=True)
    parser.add_argument('--cache', type=Path, required=True)
    parser.add_argument('--runs', type=Path, required=True)
    parser.add_argument('--restart', type=Path, help='settings.jkr from an earlier isolated run')
    args = parser.parse_args()
    if not args.game.is_file() or '1503a' not in (args.cache / 'smods/version.lua').read_text():
        parser.error('Need the game archive and matching Steamodded')
    args.runs.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        results = list(pool.map(lambda case: launch(args, case), args.cases))
    raise SystemExit(0 if all(results) else 1)


if __name__ == '__main__':
    main()
