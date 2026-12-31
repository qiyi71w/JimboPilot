"""Recorded requests of whole runs as the client now sends them: pages without counts, and the commands between them."""
from copy import deepcopy
import json

PACKS = {'TAROT_PACK', 'PLANET_PACK', 'SPECTRAL_PACK', 'STANDARD_PACK', 'BUFFOON_PACK'}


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


def check(expected, got):
    """Every action the same as the build gave when it was asked directly."""
    want = {r['id']: r['action'] for r in lines(expected) if 'id' in r}
    have = {r['id']: r['action'] for r in lines(got)}
    same = sum(have.get(k) == v for k, v in want.items())
    print(f'actions equal: {same}/{len(want)}')
    return same == len(want) == len(have)
