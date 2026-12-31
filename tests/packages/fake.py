"""A package that answers by script. `script.json` lists one behaviour for each start; the last one repeats.

ready        agree, then acknowledge every page
silent       never answer
half         stop in the middle of the first line
long         a line without end
exit         leave at once
drop         agree, then leave a second later
flood        agree and send a hundred messages in one go
driven       agree, then note each message in `heard` and say each line that is added to `say`; the line `exit` leaves
field=value  agree with that field of `ready` replaced; the value is JSON
"""
import json
import os
from pathlib import Path
import subprocess as sp
import sys
import threading
import time

HERE = Path(__file__).resolve().parent


def tell(event, **fields):
    print(json.dumps(dict(v=1, event=event) | fields), flush=True)


def hear():
    line = sys.stdin.readline()
    if not line:
        sys.exit()
    m = json.loads(line)
    with (HERE / 'received').open('a', newline='\n') as f:
        print(m['op'], file=f)
    return m


def listen():
    for line in sys.stdin:
        with (HERE / 'heard').open('a', encoding='utf-8', newline='\n') as f:
            f.write(line)
    os._exit(0)


def obey(said):
    """Only whole lines, and only those added since this start."""
    text = ''
    while True:
        with (HERE / 'say').open(encoding='utf-8', newline='\n') as f:
            f.seek(said)
            text += f.read()
            said = f.tell()
        *lines, text = text.split('\n')
        for line in lines:
            if line == 'exit':
                sys.stdout.flush()
                os._exit(5)
            print(line, flush=True)
        time.sleep(.002)


def main():
    script = json.loads((HERE / 'script.json').read_bytes())
    starts = HERE / 'starts'
    number = int(starts.read_text()) + 1 if starts.exists() else 1
    starts.write_text(str(number))
    act = script[min(number, len(script)) - 1]
    # A child that reads nothing and keeps the output open: it goes only if it is made to.
    child = sp.Popen([sys.executable, '-I', '-S', '-c', 'import time; time.sleep(3600)'], stdin=sp.DEVNULL)
    print('start', number, act, 'child', child.pid, file=sys.stderr, flush=True)
    if act == 'exit':
        sys.exit(3)
    if act == 'long':
        while True:
            sys.stdout.write('x' * 65536)
    if act == 'half':
        print('{"v":1,"event":"rea', end='', flush=True)
    if act in ('half', 'silent'):
        time.sleep(3600)
    need = hear()['need']
    ready = dict(json.loads((HERE / 'manifest.json').read_bytes()), capabilities=need, start=number)
    if act == 'driven':
        (HERE / 'say').touch()
        said = (HERE / 'say').stat().st_size
        threading.Thread(target=listen, daemon=True).start()
        tell('ready', **ready)
        obey(said)
    if '=' in act:
        name, _, value = act.partition('=')
        ready[name] = json.loads(value)
    tell('ready', **ready)
    if act == 'drop':
        time.sleep(1)
        sys.exit(4)
    if act == 'flood':
        sys.stdout.write(''.join(json.dumps(dict(v=1, event='page', start=number, n=n)) + '\n' for n in range(100)))
        sys.stdout.flush()
    while True:
        m = hear()
        if m['op'] == 'page':
            tell('page', game=m['game'], n=m['n'], counts={}, start=number)


main()
