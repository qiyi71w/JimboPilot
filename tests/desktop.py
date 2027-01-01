"""Windows side of launch.py: run the prepared client in the working folder on a desktop nobody sees.

Input is posted to the client's window. The player's desktop, mouse, keyboard and game data are not touched.
"""
import ctypes as C
import ctypes.wintypes as W
import json
import msvcrt
import os
from pathlib import Path
import sys
import time

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE / 'packages')]
import gestures
from install import install

U = C.WinDLL('user32', use_last_error=True)
K = C.WinDLL('kernel32', use_last_error=True)
for f in (U.CreateDesktopW, K.OpenProcess, K.CreateToolhelp32Snapshot):
    f.restype = W.HANDLE
U.PostMessageW.argtypes = [W.HWND, W.UINT, W.WPARAM, W.LPARAM]
U.IsWindow.argtypes = [W.HWND]
U.ShowWindow.argtypes = [W.HWND, C.c_int]
for f in (K.WaitForSingleObject, K.TerminateProcess):
    f.argtypes = [W.HANDLE, W.DWORD]
K.CloseHandle.argtypes = [W.HANDLE]
KEYS = {f'F{i}': 0x6F + i for i in range(1, 13)} | {'Escape': 0x1B}
BUTTONS = {1: (0x201, 0x202, 1), 3: (0x204, 0x205, 2)}


class Startup(C.Structure):
    _fields_ = [('size', W.DWORD), ('reserved', W.LPWSTR), ('desktop', W.LPWSTR), ('title', W.LPWSTR), ('dims', W.DWORD * 7),
                ('flags', W.DWORD), ('show', W.WORD), ('more', W.WORD), ('data', C.c_void_p), ('handles', W.HANDLE * 3)]


class Started(C.Structure):
    _fields_ = [('process', W.HANDLE), ('thread', W.HANDLE), ('pid', W.DWORD), ('tid', W.DWORD)]


class Entry(C.Structure):
    _fields_ = [('size', W.DWORD), ('usage', W.DWORD), ('pid', W.DWORD), ('heap', C.c_size_t), ('module', W.DWORD), ('threads', W.DWORD),
                ('parent', W.DWORD), ('priority', W.LONG), ('flags', W.DWORD), ('name', W.WCHAR * 260)]


def need(value):
    if not value:
        raise C.WinError(C.get_last_error())
    return value


def below(root):
    """Every process under this one, as (pid, program)."""
    shot, entry, rows = W.HANDLE(K.CreateToolhelp32Snapshot(2, 0)), Entry(), []
    entry.size = C.sizeof(entry)
    more = K.Process32FirstW(shot, C.byref(entry))
    while more:
        rows.append((entry.pid, entry.parent, entry.name))
        more = K.Process32NextW(shot, C.byref(entry))
    K.CloseHandle(shot)
    found, new = [], {root}
    while new:
        level = [(pid, name) for pid, parent, name in rows if parent in new]
        found += level
        new = {pid for pid, _ in level}
    return found


class Window:
    def __init__(self, desktop, pid):
        self.desktop, self.pid, self.handle, self.held = desktop, pid, None, 0

    def find(self):
        if self.handle and U.IsWindow(self.handle):
            return True
        self.handle = None

        @C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
        def visit(handle, _):
            pid, name = W.DWORD(), C.create_unicode_buffer(100)
            U.GetWindowThreadProcessId(W.HWND(handle), C.byref(pid))
            U.GetClassNameW(W.HWND(handle), name, 100)
            if pid.value == self.pid and 'SDL' in name.value and U.IsWindowVisible(W.HWND(handle)):
                self.handle = handle
            return True
        U.EnumDesktopWindows(self.desktop, visit, 0)
        return self.handle is not None

    def post(self, message, w, l):
        need(U.PostMessageW(self.handle, message, w, l))

    def play(self, steps):
        at = None
        for op, *x in steps:
            if op == 'sleep':
                time.sleep(x[0])
            elif op == 'focus':
                raise NotImplementedError('No window has the focus on a desktop that is not shown')
            elif op == 'show':
                U.ShowWindow(self.handle, 6 if x[0] == 'minimized' else 9)
            elif op == 'move':
                at = round(x[1]) << 16 | round(x[0])
                self.post(0x200, self.held, at)
            elif op in ('down', 'up') and x[0] in BUTTONS:
                down, up, flag = BUTTONS[x[0]]
                self.held = self.held | flag if op == 'down' else self.held & ~flag
                # The real pointer is elsewhere, and Windows says so after every move.
                self.post(0x200, self.held & ~flag if op == 'down' else self.held | flag, at)
                self.post(down if op == 'down' else up, self.held, at)
            elif op == 'down':
                self.post(0x20A, (120 if x[0] == 4 else -120 & 0xFFFF) << 16, at)
            elif op != 'up':
                key = KEYS.get(x[0]) or ord(x[0].upper())
                scan = 1 | U.MapVirtualKeyW(key, 0) << 16
                if op != 'keyup':
                    self.post(0x100, key, scan)
                if op != 'keydown':
                    self.post(0x101, key, scan | 0xC0000000)


def follow(ev, game, pid, window, handles, limit):
    """Do what the driver asks until the client ends, or until it has to be ended."""
    number, checked, deadline = 1, 0, time.monotonic() + limit
    while K.WaitForSingleObject(game, 20) == 258:
        if time.monotonic() > deadline:
            print('timeout')
            return
        if time.monotonic() - checked > 1:
            checked = time.monotonic()
            if b'Oops! The game crashed' in (ev / 'client.log').read_bytes()[-6000:]:
                return
        path = ev / f'click{number}'
        if not path.exists() or not path.stat().st_size or not window.find():
            continue
        event = json.loads(path.read_text())
        print(number, event, flush=True)
        if 'watch' in event:
            rows = below(pid)
            for child, _ in rows:
                if child not in handles:
                    handles[child] = need(K.OpenProcess(0x100000, False, child))
            (ev / f'processes{number}.json').write_text(json.dumps(rows))
            if event['watch'] == 'package':
                for child, name in rows:
                    if 'python' in name.lower():
                        end = need(K.OpenProcess(1, False, child))
                        K.TerminateProcess(end, 9)
                        K.CloseHandle(end)
            if event['watch'] == 'kill':
                (ev / 'killed').touch()
                K.TerminateProcess(game, 9)
        else:
            if number == 1 and 'x' not in event:
                window.play(gestures.EXPAND)
            window.play(gestures.step(event) if event.get('step') else gestures.gesture(event, number))
            if event['choice'] == 'restore':
                (ev / 'captured').touch()
        (ev / f'done{number}').touch()
        number += 1


def main():
    root = Path.cwd()
    ev = root / 'evidence'
    trial = json.loads((ev / 'trial.json').read_text(encoding='utf-8'))
    data = root / '游戏 数据'
    if 'build' in trial:
        install(trial['build'], data / 'Balatro', trial['script'])
    for name in ('local', 'temp', 'home'):
        (root / name).mkdir()
    env = {k: v for k, v in os.environ.items() if k.upper() in ('SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'COMSPEC', 'NUMBER_OF_PROCESSORS')}
    env.update(APPDATA=str(data), LOCALAPPDATA=str(root / 'local'), USERPROFILE=str(root / 'home'), HOME=root.as_posix(),
               TEMP=str(root / 'temp'), TMP=str(root / 'temp'), PATH=str(Path(env.get('SYSTEMROOT', r'C:\Windows')) / 'System32'),
               SDL_AUDIODRIVER='dummy', LOVELY_MOD_DIR=str(data / 'Balatro/Mods'))
    env.update({'PROBE_' + k.upper(): str(trial[k]) for k in ('route', 'mode', 'fps', 'seed', 'native', 'limit', 'decks')})
    block = C.create_unicode_buffer(''.join(f'{k}={v}\0' for k, v in sorted(env.items())) + '\0')

    name = f'JimboPilot_{os.getpid()}'
    desktop = W.HANDLE(need(U.CreateDesktopW(name, None, None, 0, 0x1FF, None)))
    need(U.SetThreadDesktop(desktop))
    log, null = (ev / 'client.log').open('wb'), open(os.devnull, 'rb')
    out, inp = msvcrt.get_osfhandle(log.fileno()), msvcrt.get_osfhandle(null.fileno())
    for handle in (out, inp):
        os.set_handle_inheritable(handle, True)
    startup, started = Startup(), Started()
    startup.size, startup.desktop, startup.flags = C.sizeof(startup), 'WinSta0\\' + name, 0x100
    startup.handles[:] = [inp, out, out]
    exe = root / 'game/Balatro.exe'
    command = C.create_unicode_buffer(f'"{exe}" --mod-dir "{data / "Balatro/Mods"}"')
    need(K.CreateProcessW(str(exe), command, None, None, True, 0x400, block, str(exe.parent), C.byref(startup), C.byref(started)))
    game = W.HANDLE(started.process)
    K.CloseHandle(started.thread)
    print('client', started.pid, flush=True)

    handles = {}
    try:
        follow(ev, game, started.pid, Window(desktop, started.pid), handles, trial['limit'])
    finally:
        # This client only, by its own handle; others may be running. One that has ended keeps its exit code.
        K.TerminateProcess(game, 90)
        K.WaitForSingleObject(game, 5000)
    code = W.DWORD()
    K.GetExitCodeProcess(game, C.byref(code))
    start, alive = time.monotonic(), []
    for pid, handle in handles.items():
        if K.WaitForSingleObject(handle, max(0, int(5000 - 1000 * (time.monotonic() - start)))):
            alive.append(pid)
    gone = dict(watched=len(handles), left=alive, seconds=round(time.monotonic() - start, 3))
    (ev / 'ended.json').write_text(json.dumps(dict(code=code.value, gone=gone)))


main()
