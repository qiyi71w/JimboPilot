"""What is said to a package offline: recorded requests of whole runs, as the client now sends them, and recorded messages.

The requests become pages without counts, and the commands between them.
"""
from copy import deepcopy
import json
import subprocess as sp

PACKS = {'TAROT_PACK', 'PLANET_PACK', 'SPECTRAL_PACK', 'STANDARD_PACK', 'BUFFOON_PACK'}
CUT = {'deadline', 'cancelled', 'superseded'}


def lines(path):
    with open(path, encoding='utf-8') as f:
        return [json.loads(x) for x in f]


def bare(page):
    page = {k: v for k, v in page.items() if k not in ('played', 'loyalty_missed')}
    if page['state'] not in PACKS:
        page['pack_choices'] = None
    return page


def commands(given, action):
    """The commands of an answer. Each names the slots as they are once those before it are done."""
    order = {zone: list(refs) for zone, refs in given.items()}
    out = []
    for step in action['steps']:
        if step['op'] == 'move':
            row = order[step['zone']]
            a, b = row.index(step['ref']), row.index(step['anchor'])
            row.insert(b, row.pop(a))
            out.append(f"{'move_hand' if step['zone'] == 'hand' else 'move_joker'} {a} {b}")
            continue
        words = [step['op']]
        if 'zone' in step:
            words.append(str(order[step['zone']].index(step['ref'])))
        if 'cards' in step:
            words.append(str(sum(1 << order['hand'].index(ref) for ref in step['cards'])))
        out.append(' '.join(words))
    return out


def text(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'))


def write(source, out):
    """One page a line, tab separated: game, command, page, and for a page with a request its id, targets and last command."""
    last = {}
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        for row in lines(source):
            ask = row['ask']
            game, page, code = ask['game'], bare(ask['visible']), None
            if game in last:
                before, targets, action = last[game]
                *moves, code = commands(targets, action)
                assert code == ask['previous'], (game, ask['id'])
                for move in moves:
                    op, a, b = move.split()
                    before = deepcopy(before)
                    zone = before['hand' if op == 'move_hand' else 'jokers']
                    zone.insert(int(b), zone.pop(int(a)))
                    print(game, text(move), text(before), sep='\t', file=f)
            print(game, text(code), text(page), ask['id'], text(ask['targets']), text(ask['previous']), sep='\t', file=f)
            last[game] = page, ask['targets'], row['told']['action']


def direct(package, pages, out):
    """Says the same to the package without the client's bridge, and writes down what offline.lua does."""
    manifest = json.loads((package / 'manifest.json').read_bytes())
    program, *args = manifest['entry']
    p = sp.Popen([package / program, *args], cwd=package, stdin=sp.PIPE, stdout=sp.PIPE, stderr=sp.DEVNULL)

    def say(**message):
        p.stdin.write(text(dict(v=1) | message).encode() + b'\n')
        p.stdin.flush()

    def hear(event):
        m = json.loads(p.stdout.readline())
        assert m['event'] == event, m
        return m
    say(op='hello', need=['visible-v2', 'counts-v1', 'targets', 'immediate'])
    hear('ready')
    with open(pages, encoding='utf-8') as source, open(out, 'w', encoding='utf-8', newline='\n') as f:
        for n, row in enumerate(source, 1):
            game, command, page, *ask = row.rstrip('\n').split('\t')
            say(op='page', game=game, n=n, command=json.loads(command), turned=[], visible=json.loads(page), counts=None)
            told = dict(n=n, counts=hear('page')['counts'])
            if ask:
                number, targets, previous = map(json.loads, ask)
                say(op='ask', game=game, point=str(n), id=n, page=n, targets=targets, previous=previous, ready=True, think=False)
                told.update(id=number, action=hear('immediate')['action'])
                hear('end')
            print(text(told), file=f)
    p.stdin.close()
    assert p.wait(30) == 0


def check(unbridged, recorded, got):
    """Every count and action the same as without the bridge, and every action the one on record."""
    want, have = lines(unbridged), lines(got)
    equal = sum(a == b for a, b in zip(want, have))
    acts = {r['id']: r['action'] for r in have if 'id' in r}
    known = {r['id']: r['action'] for r in lines(recorded) if 'id' in r}
    same = sum(acts.get(k) == v for k, v in known.items())
    print(f'same as without the bridge: {equal}/{len(want)} pages with {len(acts)} actions; actions as recorded: {same}/{len(known)}')
    return equal == len(want) == len(have) and same == len(known) == len(acts)


def script(source, out):
    """A record of messages for offline.lua: what to send, and which event to wait for. First the questions that were cut short."""
    rows = lines(source)
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        for m in (row['expect'] for row in rows if 'expect' in row):
            if m['event'] == 'end' and m['reason'] in CUT:
                print('cut', m['id'], sep='\t', file=f)
        for row in rows:
            if 'send' in row:
                print(row['send']['op'], text(row['send']), sep='\t', file=f)
            else:
                print('expect', row['expect']['event'], sep='\t', file=f)


def settled(m):
    """A message without what differs by system and by speed. A question that was cut short can have come any way."""
    m = {k: v for k, v in m.items() if k not in ('ms', 'restore_ms')}
    if m['event'] == 'ready':
        m = {k: m[k] for k in ('v', 'event', 'protocol', 'capabilities', 'stakes', 'inputs', 'engine', 'sha256', 'source')}
    if m['event'] == 'end' and m['reason'] in CUT:
        m = {k: v for k, v in m.items() if k not in ('stage', 'triggered')}
    return m


def compare(source, got):
    want = [settled(row['expect']) for row in lines(source) if 'expect' in row]
    have = [settled(m) for m in lines(got)]
    for a, b in zip(want, have):
        if a != b:
            print('expected', text(a)[:400], '\n     got', text(b)[:400])
    print(f'answers as recorded: {sum(a == b for a, b in zip(want, have))}/{len(want)}')
    return want == have
