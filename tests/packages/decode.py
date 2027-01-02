"""Put recorded advice through the mod's own advice, guidance and single step, without the game. Linux or Windows Python.

Every recorded page is laid out as a table, the recorded answer is given to it, and one single step carries it out. The
commands the mod then takes down must be those that the answer stands for. Where the recording also tells what was done in
the game, that must be the same again.
"""
import argparse
from collections import Counter
from copy import deepcopy
import json
import os
from pathlib import Path
import re
import shutil
import sys
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
from offline import Lua
from samples import bare, commands, lines


def placed(targets, action):
    """The same answer about the cards as the mod names them: by area and place, counted from 1."""
    name = {ref: f'{zone}:{i}' for zone, refs in targets.items() for i, ref in enumerate(refs, 1)}
    steps = [{k: [name[r] for r in v] if k == 'cards' else name[v] if k in ('ref', 'anchor') else v for k, v in s.items()}
             for s in action['steps']]
    return dict(action, steps=steps)


def whole(run):
    """A game played by the earlier prototype: its pages, its advice and the commands that the game accepted."""
    evidence = run / 'evidence'
    pages = {m['n']: m['visible'] for m in lines(evidence / 'relay/1/received.jsonl') if m['op'] == 'page'}
    asks, actions, done = {}, {}, {}
    for e in lines(evidence / 'events.jsonl'):
        if e['event'] == 'post' and e['value'].get('op') == 'ask':
            asks[e['value']['id']] = e['value']
        elif e['event'] == 'advice':
            actions[e['id']] = e['value']['action']
        elif e['event'] == 'accepted':
            done.setdefault(e['id'], []).append(e['value']['command'])
    for i, action in actions.items():
        want = commands(asks[i]['targets'], action)
        assert want == done[i], (run.name, i, want, done[i])
        yield dict(name=f'{run.name} {i}', view=pages[asks[i]['page']], action=placed(asks[i]['targets'], action), commands=want)


def sampled(folder):
    for row, told in zip(lines(folder / 'requests.jsonl'), lines(folder / 'answers.jsonl')[1:], strict=True):
        ask = row['ask']
        assert ask['id'] == told['id']
        yield dict(name=f"sample {ask['id']}", view=bare(ask['visible']), action=placed(ask['targets'], told['action']),
                   commands=commands(ask['targets'], told['action']))


def constructed(rows):
    """What no recording has: the Boss drawn again, and the same advice about Jokers that lie face down."""
    blind = next(r for r in rows if r['view']['state'] == 'BLIND_SELECT' and not r['view']['boss_rerolled'])
    for voucher in ('v_directors_cut', 'v_retcon'):
        case = deepcopy(blind)
        case['view'].update(dollars=10, bankrupt_at=0, used_vouchers=[voucher])
        case.update(name=f'constructed {voucher}', action=dict(steps=[dict(op='reroll_boss')], reread=True, sale_prefix=False),
                    commands=['reroll_boss'])
        yield case
    for row in rows:
        steps = row['action']['steps']
        if any(s['op'] == 'sell_joker' or s['op'] == 'move' and s['zone'] == 'jokers' for s in steps):
            case = deepcopy(row)
            view = case['view']
            view['hidden_jokers'], view['jokers'] = view['jokers'], [dict(unknown=True) for _ in view['jokers']]
            case['name'] = 'face down ' + row['name']
            yield case


def strays(rows):
    """Recorded advice that moves cards first, with cards moved by hand at some point of it. See decode.lua."""
    for row in rows:
        steps = row['action']['steps']
        if steps[0]['op'] == 'move' != steps[-1]['op']:
            for stray in ('undone', 'byHand', 'scattered', 'late', 'holed'):
                yield dict(row, name=f"{stray} {row['name']}", stray=stray)


def centers(game):
    """What the game says about its consumables."""
    with zipfile.ZipFile(game) as z:
        source = z.read('game.lua').decode('utf-8')
    found = re.findall(r'^\s+(c_\w+)=\s*\{.*?set = "(?:Tarot|Planet|Spectral)".*?config = (\{.*\})\}', source, re.M)
    return '{' + ','.join(f'{key}={config}' for key, config in found) + '}', len(found)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--luajit', type=Path, required=True, help='libluajit-5.1.so.2, or lua51.dll of the game')
    parser.add_argument('--json', type=Path, required=True, help="Steamodded's libs/json/json.lua")
    parser.add_argument('--game', type=Path, required=True, help='the game archive')
    parser.add_argument('--whole', type=Path, nargs='*', default=[], help='runs of the earlier prototype')
    parser.add_argument('--samples', type=Path, help='folder with requests.jsonl and answers.jsonl')
    parser.add_argument('--run', type=Path, required=True, help='a new folder outside the repository')
    args = parser.parse_args()
    args.run.mkdir(parents=True)
    rows = [case for run in args.whole for case in whole(run)]
    recorded = len(rows)
    if args.samples:
        rows += sampled(args.samples)
    given = len(rows)
    rows += list(constructed(rows[:given])) + list(strays(rows[:given]))
    strayed = sum('stray' in row for row in rows)
    shutil.copyfile(args.json, args.run / 'json.lua')
    with open(args.run / 'cases.jsonl', 'w', encoding='utf-8', newline='\n') as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False) + '\n')
    table, known = centers(args.game)
    (args.run / 'centers.lua').write_text('return ' + table, encoding='utf-8')
    lua, root = Lua(args.luajit.resolve()), HERE.parents[1]
    os.chdir(args.run)
    message = lua.run('decode.lua', root.as_posix(), 'cases.jsonl')
    if message:
        raise SystemExit(message)
    result = json.loads(Path('result.json').read_text(encoding='utf-8'))
    ends = Counter(row['action']['steps'][-1]['op'] for row in rows[:recorded])
    moved = [row['action']['steps'] for row in rows[:recorded] if row['action']['steps'][0]['op'] == 'move']
    both = sum({'hand', 'jokers'} <= {s.get('zone') for s in steps if s['op'] == 'move'} for steps in moved)
    print(f"{result['done']}/{len(rows)} carried out as advised; {recorded} from whole games, with {len(moved)} that move cards first, "
          f'{both} of them in both rows; {known} consumables known')
    print(f'{strayed} of these with cards moved by hand, or with a step left out of the list')
    print('whole games end in', dict(sorted(ends.items())))
    for line in list(result['failed'])[:20]:
        print('failed', line)
    raise SystemExit(result['done'] != len(rows))


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    main()
