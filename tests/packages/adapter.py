"""Development package p4a8-dev1-counts: build 04 behind the counts-v1 messages.

`build/` beside this file leads to the untouched build. Its own code answers and counts; only the messages are new.
"""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / 'build'))
import service
from jimbomind.own import visible_live as vl
from jimbomind.own.public_counts import Counts, acted_on

service.CAPS = ['visible-v2', 'counts-v1', 'targets', 'immediate', 'rollout', 'cancel']
VERSION = 'p4a8-dev1/1'
PAGE = {'v', 'op', 'game', 'n', 'command', 'turned', 'visible', 'counts'}
OPS = service.BUTTONS | set(service.OBJECT) | {'play', 'discard', 'move_hand', 'move_joker', 'sort'}
require = service.require


class Refused(Exception):
    pass


def rows(table):
    """A table by looks as sorted rows. A Counter also answers for what it does not hold, so its zeros are no state."""
    return [[list(key), n] for key, n in sorted(table.items(), key=lambda row: tuple(map(str, row[0])))
            if n or not isinstance(table, Counter)]


def save(c):
    return dict(version=VERSION, late=c.late, choices=c.choices, missed=c.missed, played=rows(c.played), loose=rows(c.loose),
                debuffed=rows(c.debuffed), op=c.op, fresh=rows(c.fresh), had=None if c.had is None else rows(c.had), grew=c.grew,
                limit=c.limit, hid=c.hid)


def whole(n):
    return type(n) is int and n >= 0


def table(source, kind, width, valid):
    require(type(source) is list and all(type(row) is list and len(row) == 2 for row in source))
    out = kind()
    for key, value in source:
        require(type(key) is list and len(key) == width and all(type(x) in (str, int, float) or x is None for x in key) and valid(value))
        out[tuple(key)] = value
    require(len(out) == len(source))
    return out


def load(saved):
    try:
        require(type(saved) is dict and saved['version'] == VERSION and saved['late'] is False)
        c = Counts(late=False)
        require(set(saved) == set(save(c)))
        c.choices, c.missed, c.op, c.grew, c.limit, c.hid = (saved[k] for k in ('choices', 'missed', 'op', 'grew', 'limit', 'hid'))
        require(c.choices in (None, 1, 2) and type(c.choices) is not bool and whole(c.missed) and (c.op is None or c.op in OPS))
        require(type(c.grew) is list and all(type(x) is bool for x in c.grew) and type(c.hid) is bool)
        require(c.limit is None or type(c.limit) in (int, float))
        for name, width in (('played', 4), ('loose', 3)):
            setattr(c, name, table(saved[name], dict, 6, lambda v: type(v) is list and len(v) == width and all(type(x) is int for x in v)))
        c.debuffed, c.fresh = (table(saved[k], Counter, 6, whole) for k in ('debuffed', 'fresh'))
        c.had = None if saved['had'] is None else table(saved['had'], Counter, 2, whole)
        return c
    except (KeyError, TypeError, ValueError) as e:
        raise Refused('counts') from e


def put(c, page):
    """What Counts.see writes on a page, from counts that already are those of this page: read again, they could change."""
    page.update(pack_choices=c.choices, loyalty_missed=c.missed)
    c._cover(page)
    pillar = vl.pillar(page)
    page['played'] = [c._row(look, (*x[:3], c.fresh[look]) if pillar else x) for look, x in sorted(c.played.items()) if x[0]]


def bare(page):
    """The page in the package's own order, once it is known to be one."""
    try:
        require(type(page) is dict and 'played' not in page and 'loyalty_missed' not in page)
        page['unseen']['cards'].sort(key=vl._inventory_key)
        page['discard'].sort(key=vl._inventory_key)
        page['hidden_jokers'].sort(key=vl._joker_key)
        require(page['state'] in vl._PACKS or page['pack_choices'] is None)
        vl.restore(dict(page, played=[], loyalty_missed=0))
        require(page['stake'] == 8 and page['win_ante'] == 8 and page['ante'] <= 8)
        return page
    except (KeyError, TypeError, ValueError, AttributeError, IndexError, OverflowError) as e:
        raise Refused('page') from e


class Table:
    """The page registered last, and the counts on it."""

    def __init__(self):
        self.page = self.game = self.n = self.counts = None

    def take(self, m):
        page, game, n, counts = self.page, self.game, self.n, self.counts
        self.__init__()  # whatever fails below, the next page starts anew
        command, turned = m.get('command'), m.get('turned')
        if set(m) != PAGE or not service.identifier(m['game']) or not whole(m['n']) or type(turned) is not list or (
                command is not None and (m['counts'] is not None or not self.known(command))):
            raise Refused('invalid')
        if command is None:
            if turned:
                raise Refused('turned')
            counts = Counts(late=False) if m['counts'] is None else load(m['counts'])
            new = bare(m['visible'])
            if m['counts'] is None:
                counts.see(new)
            else:
                put(counts, new)
        else:
            if page is None or (m['game'], m['n']) != (game, n + 1):
                raise Refused('order')
            try:
                slots = acted_on(page, command)
            except (KeyError, IndexError, ValueError) as e:
                raise Refused('invalid') from e
            cards = self.shown(page, slots, turned)
            new = bare(m['visible'])
            try:
                counts.act(page, command, cards, new)
            except (KeyError, IndexError, ValueError, StopIteration) as e:
                raise Refused('invalid') from e
            counts.see(new)
        try:
            vl.restore(new)
        except (KeyError, TypeError, ValueError, IndexError) as e:
            raise Refused('page') from e
        self.page, self.game, self.n, self.counts = new, m['game'], m['n'], counts

    @staticmethod
    def known(command):
        if not service.identifier(command):
            return False
        op, *args = command.split(' ')
        return op in OPS and all(x.isascii() and x.isdecimal() for x in args)

    @staticmethod
    def shown(page, slots, turned):
        try:
            seen = {row['slot']: vl._card(row['card'], 'deck', vl._PLAYING) for row in turned if set(row) == {'slot', 'card'}}
        except (KeyError, TypeError, ValueError) as e:
            raise Refused('turned') from e
        down = {i for i in slots if page['hand'][i].get('unknown')}
        if len(seen) != len(turned) or set(seen) != down:
            raise Refused('turned')
        return [seen.get(i, page['hand'][i]) for i in slots]


def serve(runtime, details):
    """service.serve with pages: they are registered here, and an ask names one instead of bringing it."""
    active, high, agreed, now = None, 0, False, Table()
    with ThreadPoolExecutor(max_workers=1) as pool:
        for raw in sys.stdin.buffer:
            key = {}
            try:
                require(len(raw) <= 1048576)
                m = json.loads(raw)
                require(type(m) is dict)
                op = m['op']
                if op in ('ask', 'cancel'):
                    key = {k: m[k] for k in ('game', 'point', 'id')}
                    require(service.identifier(key['game']) and service.identifier(key['point']))
                    require(type(key['id']) is int and 0 < key['id'] < 2**53)
                require(type(m['v']) is int and m['v'] == service.PROTOCOL, 'protocol')
                if op == 'hello':
                    require(not agreed, 'already_negotiated')
                    require(isinstance(m['need'], list) and all(x in service.CAPS for x in m['need']), 'capability')
                    agreed = True
                    service.emit('ready', **details)
                    continue
                require(agreed, 'handshake_required')
                if op == 'quit':
                    break
                if op == 'page':
                    if active:
                        active.end('superseded')
                    try:
                        now.take(m)
                    except Refused as e:
                        service.emit('page-error', game=m.get('game'), n=m.get('n'), code=str(e))
                        print('page refused:', e, repr(e.__cause__), file=sys.stderr, flush=True)
                    else:
                        service.emit('page', game=now.game, n=now.n, counts=save(now.counts))
                    continue
                with service.LOCK:
                    if op == 'cancel':
                        require(active and active.identity == key and not active.closed, 'stale')
                        active.end('cancelled')
                        continue
                    require(op == 'ask' and 'visible' not in m)
                    number = m.pop('page')
                    require(key['id'] > high, 'stale')
                    require(now.page is not None and (key['game'], number) == (now.game, now.n), 'stale')
                    high = key['id']
                    if active:
                        active.end('superseded')
                    active = service.Job(dict(m, visible=now.page), key)
                    pool.submit(active.run, *runtime).add_done_callback(service.worker_done)
            except (KeyError, ValueError, TypeError, RecursionError) as e:
                code = str(e) if str(e) in ('protocol', 'capability', 'handshake_required', 'already_negotiated', 'stale') else 'invalid'
                service.emit('reject', code=code, **key)
        if active:
            active.end('shutdown')
    service.emit('bye')


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='strict', newline='\n')
    try:
        runtime, details = service.start(4)
        manifest = json.loads((HERE / 'manifest.json').read_bytes())
    except (ImportError, OSError, ValueError, RuntimeError, KeyError) as e:
        print('startup failed:', repr(e), file=sys.stderr, flush=True)
        service.emit('fatal', code='missing_file' if isinstance(e, FileNotFoundError) else 'startup_failed')
        sys.exit(2)
    serve(runtime, details | manifest)
