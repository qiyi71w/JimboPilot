"""Check the results and the plan of continuous play without the game: the sums against a count of their own, the rules,
full disks and broken writes."""
import argparse
import itertools
import json
from pathlib import Path
import random
import shutil
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / 'packages'))
sys.dont_write_bytecode = True
from offline import Lua

PACKAGES = [dict(package='one', engine='e1', sha256='w1'), dict(package='one', engine='e2', sha256='w1'), dict(package='two', engine='e2', sha256='w2')]
STRATEGIES = ('fast', 'balanced', 'deep')


def entry(dice, number):
    started = 1_700_000_000 + number * 1000
    return dict(v=1, id=f'{number:016x}', deck=dice.choice(('b_red', 'b_blue', 'b_erratic')), stake=dice.choice((1, 5, 8)),
                seed=dice.choice(('HERE', 'AB12CD34')), started=started, at=started + 900, ended=started + 900, seconds=900.5,
                ante=dice.randint(1, 8), round=dice.randint(1, 24), best=dice.choice((0, 120, 3.25e12)), decisions=40, timed=30, waited=12.75,
                rollouts=dice.randint(0, 9), made={k: dice.randint(0, 3) for k in dice.sample(('player', 'step', 'auto'), dice.randint(0, 3))},
                strategies={k: dice.randint(0, 2) for k in dice.sample(STRATEGIES, dice.randint(0, 2))},
                packages=dice.sample(PACKAGES, dice.choice((0, 1, 1, 1, 2))), result=dice.choice(('win', 'win', 'loss', 'loss', 'broken')),
                **(dict(joined=True) if dice.random() < .2 else {}), **(dict(plan=f'{number // 40:016x}') if dice.random() < .7 else {}))


def traits(e):
    """What each filter looks at, worked out apart from tally.lua."""
    helper = sum(n for by, n in e['made'].items() if by != 'player') > 0
    player = e['made'].get('player', 0) > 0 or e.get('joined', False)
    used = [k for k, n in e['strategies'].items() if n]
    packages = [' '.join(p[k] for k in ('package', 'engine', 'sha256')) for p in e['packages']]
    return dict(kind='manual' if not helper else 'mixed' if player else 'auto', deck=e['deck'], stake=e['stake'],
                strategy='none' if not used else used[0] if len(used) == 1 else 'mixed',
                package='none' if not packages else packages[0] if len(packages) == 1 else 'mixed')


def count(rows):
    decided = ''.join(dict(win='W', loss='L').get(e.get('result'), '') for e in rows)
    won, lost = decided.count('W'), decided.count('L')
    return [len(rows), won, lost, sum(e.get('result') == 'broken' for e in rows), f'{won / (won + lost):.6f}' if decided else '-',
            len(decided) - len(decided.rstrip('W')), max(map(len, decided.split('L'))),
            len(decided) - len(decided.rstrip('L')), max(map(len, decided.split('W')))]


def sums(lua, folder, root):
    dice = random.Random(9)
    done = [entry(dice, n) for n in range(1, 301)]
    # Still being played: the last one of the list, in a file of its own.
    playing = entry(dice, 301)
    for key in ('result', 'ended'):
        del playing[key]
    lines = []
    for e in done:
        lines.append(json.dumps(e))
        if dice.random() < .1:
            # A second result of a run that has one, and what an interrupted write leaves.
            lines += [json.dumps(dict(dice.choice(done[:e['id'] and int(e['id'], 16)]), result='win')), json.dumps(e)[:dice.randint(1, 300)], '']
    (folder / '1.jsonl').write_text(''.join('\n' + x for x in lines))
    own = f'1-{playing["id"]}.jsonl'
    (folder / own).write_text('\n' + json.dumps(dict(playing, made={})) + '\n' + json.dumps(playing) + '\n' + json.dumps(playing)[:99])
    (folder / 'names').write_text(f'1.jsonl {own}')
    (folder / 'open').write_text('301')
    rows = [(e, traits(e)) for e in [*done, playing]]
    values = {k: [None, *dict.fromkeys(t[k] for _, t in rows)] for k in rows[0][1]}
    filters = [dict(zip(('range', *values), combo)) for combo in itertools.product((None, 'launch', 'series', 10, 50, 100), *values.values())]
    # The newest continuous run is that of the newest entry which belongs to one.
    newest = [e['plan'] for e, _ in rows if 'plan' in e][-1]
    (folder / 'filters').write_text('\n'.join(json.dumps({k: v for k, v in f.items() if v is not None}) for f in filters))
    message = lua.run(HERE / 'results.lua', root, 'sums', folder, folder / 'out')
    if message:
        return message
    wrong = 0
    for f, line in zip(filters, (folder / 'out').read_text().splitlines(), strict=True):
        found = [e for e, t in rows if all(f[k] in (None, t[k]) for k in values) and (f['range'] != 'launch' or e['seed'] == 'HERE')
                 and (f['range'] != 'series' or e.get('plan') == newest)]
        if isinstance(f['range'], int):
            found = found[-f['range']:]
        expected = ' '.join(map(str, count(found)))
        if line != expected:
            wrong += 1
            if wrong < 4:
                print(f, 'is', line, 'not', expected)
    print(f'sums: {len(filters)} filters over {len(rows)} entries, {wrong} wrong')
    return wrong and 'the sums differ'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--luajit', type=Path, required=True, help='libluajit-5.1.so.2, or lua51.dll of the game')
    parser.add_argument('--json', type=Path, required=True, help="Steamodded's libs/json/json.lua")
    args = parser.parse_args()
    # By hand: two wins, a loss, an interrupted run, three wins.
    assert count([dict(result=r) for r in ('win', 'win', 'loss', 'broken', 'win', 'win', 'win')]) == [7, 5, 1, 1, '0.833333', 3, 3, 0, 1]
    assert count([dict(result='loss'), dict(result='loss'), {}]) == [3, 0, 2, 0, '0.000000', 0, 0, 2, 2] and count([{}])[4] == '-'
    lua, root, failed = Lua(args.luajit.resolve()), HERE.parent / 'JimboPilot', 0
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        shutil.copyfile(args.json, folder / 'json.lua')
        for part in ('rules', 'many', 'full', 'queue', 'journal', 'overflow', 'legacy', 'scores', 'untouched', 'deleted', 'page', 'notice', 'cuts',
                     'modes', 'plan', 'asks', 'planCuts', 'decks', 'deal'):
            message = lua.run(HERE / 'results.lua', root, part, folder, '')
            failed += message is not None
            if message:
                print(part, 'FAILED', message, flush=True)
        message = sums(lua, folder, root)
        if message:
            failed += 1
            print('sums FAILED', message)
    raise SystemExit(failed)


if __name__ == '__main__':
    main()
