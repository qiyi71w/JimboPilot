"""After runs of route R: compare evenings that were broken off with one that was not, and what the game saved.

python3 tests/saved.py steps <whole run> <run>...     every page the package was told and every count it returned
python3 tests/saved.py saves <bare run> <with run>... when the game saved, what it saved, and how much was added
"""
import json
from pathlib import Path
import re
import sys

# What R-Whole may not miss: the places where an evening is broken off.
PLACES = {'first blind', 'face down', 'discard', 'hand', 'cash', 'shop', 'reroll', 'pack', 'second pick', 'left pack', 'joker picked',
          'next blind', 'selected', 'last'}
# Facts nobody can see on the table, by their names in the game and on a page.
HIDDEN = re.compile(r'seed|pseudorandom|sort_id|unique_val|playing_card"|played_this_ante|wheel_flipped|facing"|grant|"steps"|targets')


def rows(run, name):
    return [json.loads(line) for line in (Path(run) / 'evidence' / name).read_text(encoding='utf-8').splitlines()]


def plain(text):
    """Going on with a saved run, the game itself forgets this flag of the last blind."""
    return re.sub(r'"prepped":\w+', '"prepped":0', text)


def steps(whole, runs):
    """Several runs of one evening are one: each R-Quit run does the part up to where the client ended."""
    first = rows(whole, 'steps.jsonl')
    truth = {row['step']: row for row in first}
    good = len(truth) == len(first) and PLACES == {row['at'] for row in first if row['at']} and all(row['how'] == 'played' for row in first)
    print(Path(whole).name, len(truth), 'steps, whole', good)
    told = {}
    for run in runs:
        mode = json.loads((Path(run) / 'evidence/trial.json').read_text(encoding='utf-8'))['mode']
        ended = (Path(run) / 'evidence/result').read_text(encoding='utf-8') == 'ok'
        good &= ended
        told.setdefault(mode, []).extend((Path(run).name, row) for row in rows(run, 'steps.jsonl'))
    for mode, done in told.items():
        bad, flags, back, previous = [], [], [], 0
        for run, row in done:
            want = truth[row['step']]
            at = (run, row['step'], row['how'])
            if row['counts'] != want['counts']:
                bad.append((*at, 'counts', want['counts'], row['counts']))
            if plain(row['text']) != plain(want['text']):
                bad.append((*at, 'page'))
            elif row['text'] != want['text']:
                flags.append(row['step'])
            if row['reason'] != want['reason'] and row['step'] > 1:
                bad.append((*at, 'started empty', row['reason']))
            if row['how'] not in ('played', 'cut'):
                back.append((evening(truth, previous), f"{row['step']} {row['command'] or 'same page'}"))
                if row['step'] > previous:
                    bad.append((*at, 'went on later than it stopped'))
            elif row['step'] > 1 and (row['command'], row['turned']) != (want['command'], want['turned']):
                bad.append((*at, 'command', row['command'], row['turned']))
            previous = row['step']
        names = {row['game'] for _, row in done}
        cut = {truth[row['step']]['at'] for _, row in done if row['how'] == 'cut'}
        places = {name for (name, _) in back} | cut
        missing = PLACES - places - ({'first blind'} if cut else set())
        print(f'{mode}: {len(done)} pages compared, different {len(bad)}, names of the run {len(names)}, not broken off at {sorted(missing)}')
        print('  only the forgotten flag differs on steps', flags)
        print('  went on after', *(f'\n    {where}: at {to}' for where, to in back), *(f'\n    {where}: in the middle' for where in sorted(cut)))
        for x in bad[:10]:
            print('  DIFFERENT', *x)
        good &= not bad and len(names) == 1 and not missing and {row['step'] for _, row in done} == set(truth)
    return good


def evening(truth, step):
    return truth[step]['at'] if step else 'start'


def saves(bare, runs):
    base = rows(bare, 'saves.jsonl')
    good = bool(base) and not any('JimboPilot' in p.read_text(encoding='utf-8') or 'jimbopilot' in p.read_text(encoding='utf-8')
                                  for p in (Path(bare) / 'evidence').glob('save*.txt') if resumed(bare) is None)
    print(Path(bare).name, len(base), 'calls,', sum(row['written'] for row in base), 'saved')
    when = ('turn', 'doing', 'state', 'action', 'from', 'written')
    for run in runs:
        mine = rows(run, 'saves.jsonl')
        seed = json.loads((Path(run) / 'evidence/trial.json').read_text(encoding='utf-8'))['seed']
        other = [(a, b) for a, b in zip(base, mine) if any(a[k] != b[k] for k in when)]
        # The game draws the hands of the Orbital Tag from a list in no fixed order: they differ between two bare runs, too.
        raw, packed, differ, hidden, drawn = [], [], [], [], []
        for i, row in enumerate(mine, 1):
            if not row['written']:
                continue
            raw.append(row['raw'] - row['bareRaw'])
            packed.append((row['packed'] - row['barePacked'], row['packed']))
            lines, others = ((Path(r) / f'evidence/save{i}.txt').read_text(encoding='utf-8').splitlines() for r in (run, bare))
            extra = [line for line in lines if re.match(r'/JimboPilot/|/GAME/jimbopilot=', line)]
            kinds = [line.partition('=')[0] for line in extra]
            hidden += [(i, kind) for kind, line in zip(kinds, extra) if HIDDEN.search(line) or seed in line]
            if not set(kinds) <= {'/GAME/jimbopilot', *('/JimboPilot/' + k for k in ('page', 'counts', 'command', 'turned'))}:
                differ.append((i, 'unknown fields', kinds))
            rest, others = ({line.partition('=')[0]: line for line in text if not re.match(r'/JimboPilot/|/GAME/jimbopilot=', line)
                             and not CLOCKS.search(line)} for text in (lines, others))
            for k in sorted(set(rest) | set(others)):
                if rest.get(k) != others.get(k):
                    (drawn if k.startswith('/GAME/orbital_choices/') else differ).append((i, rest.get(k), others.get(k)))
        same = len(mine) == len(base) and not other
        print(f'{Path(run).name}: calls {len(mine)}, saved {sum(row["written"] for row in mine)}, same moments {same}, '
              f'other values {len(differ)}, hidden facts {len(hidden)}, other hands for the Orbital Tag {len(drawn)}')
        if raw:
            share = [100 * more / whole for more, whole in packed]
            print(f'  added to the file, packed: {min(x for x, _ in packed)}..{max(x for x, _ in packed)} bytes, {min(share):.0f}..{max(share):.0f}% '
                  f'of it; before packing {min(raw)}..{max(raw)}')
        print('  carried', [row.get('carries') for row in mine if row['written']])
        for x in (*other[:5], *differ[:10], *hidden[:10]):
            print('  DIFFERENT', x)
        good &= same and not differ and not hidden
    return good


# Numbers the game draws from one counter for everything it ever made, the assistant's panel included.
CLOCKS = re.compile(r'/(sort_id|unique_val|unique_val__saved_ID|ID)=|/ACTION/card=')


def resumed(run):
    """What a run went on with, if it did."""
    found = re.search(r'\tgoes on\t(.*)', (Path(run) / 'evidence/timing').read_text(encoding='utf-8'))
    return found and found[1]


if __name__ == '__main__':
    how, one, *others = sys.argv[1:]
    raise SystemExit(0 if {'steps': steps, 'saves': saves}[how](one, others) else 1)
