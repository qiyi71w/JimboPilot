"""After a run of route H: compare the counts the package returned with what the judge saw behind the cards.

python3 tests/counts.py <run>...            the counts, the commands and every start from empty counts
python3 tests/counts.py --same <run> <run>  two runs whose commands must agree in everything but who gave them
"""
from collections import Counter
import json
from pathlib import Path
import sys

# Why counts may start empty. Anything else is a fault.
ALLOWED = {'start', 'hurried', 'closed'}
OPS = {'select', 'skip', 'play', 'discard', 'cash_out', 'buy', 'buy_use', 'redeem', 'open', 'pick', 'use', 'skip_pack', 'sell_joker',
       'sell_consumable', 'reroll', 'end_shop', 'reroll_boss', 'move_hand', 'move_joker', 'sort'}


def lines(run, name):
    return [json.loads(x) for x in (Path(run) / 'evidence' / name).read_text(encoding='utf-8').splitlines()]


def missed(judge):
    """Loyalty Card last counted the hand it tells of; every later one it did not."""
    loyalty = judge['loyalty']
    if not loyalty:
        return 0
    last = loyalty['created'] + loyalty['every'] - 1 - loyalty['shown']
    return (loyalty['hands'] - 1 - last) % (loyalty['every'] + 1)


def check(pages):
    """What is wrong on which page, and the pages that fall short only because their counts started empty.

    Counts that start empty in the middle of an ante know nothing of the cards played before, so they can be too low
    until it ends. Of the hands Loyalty Card did not count they then know those since that start, no more and no less,
    and all of them once it has counted one again.
    Too high is wrong on any page. What was known of the last pack stays known.
    """
    bad, short = [], []
    marks = packed = False
    ante = None
    base, card, shown, since = 0, None, None, 0
    for n, told, counts, judge in pages:
        if told['command'] is None and told['counts'] is None:
            marks = packed = False
            ante = judge['ante']
            if judge['loyalty']:
                base, card, shown, since = missed(judge), *(judge['loyalty'][k] for k in ('created', 'shown', 'hands'))
            else:
                card = None
        marks = marks or judge['ante'] != ante or not any(row['marked'] for row in judge['rows'])
        played = {tuple(look): row for look, row in counts['played']}
        there = {tuple(row['look']) for row in judge['rows']}
        for look, (_, least, most, _) in played.items():
            if look not in there and least > 0:
                bad.append((n, 'played', list(look), 'no such card', (least, most)))
        for row in judge['rows']:
            _, least, most, _ = played.get(tuple(row['look']), (0, 0, 0, 0))
            if not least <= row['marked'] <= most:
                known = marks or row['marked'] < least
                (bad if known else short).append((n, 'played', row['look'], row['marked'], (least, most)))
        if judge['loyalty']:
            turn = judge['loyalty']['every'] + 1
            if judge['loyalty']['created'] != card:
                card = since = judge['loyalty']['created']
                base, shown = 0, judge['loyalty']['shown']
            if judge['loyalty']['shown'] != shown:
                base, shown = 0, None
            # The card shows turns only, so a whole turn too many is told by the hands there were.
            if counts['missed'] > judge['loyalty']['hands'] - since:
                bad.append((n, 'missed', counts['missed'], 'hands', judge['loyalty']['hands'] - since))
            elif counts['missed'] % turn != missed(judge):
                known = counts['missed'] % turn != (missed(judge) - base) % turn
                (bad if known else short).append((n, 'missed', counts['missed'], missed(judge)))
        packed = packed or told['state'].endswith('_PACK') or counts['choices'] is not None
        if counts['choices'] != judge['pack_choices'] and (counts['choices'] is not None or
                                                           packed and not told['state'].endswith('_PACK')):
            bad.append((n, 'choices', counts['choices'], judge['pack_choices']))
    return bad, sorted({x[0] for x in short})


def audit(run):
    wire, judge = lines(run, 'wire.jsonl'), {row['n']: row for row in lines(run, 'judge.jsonl')}
    told = {m['n']: m for m in wire if m.get('op') == 'page' and not m['again']}
    answers = {m['n']: m['counts'] for m in wire if m.get('event') == 'page'}
    refused = [m for m in wire if m.get('event') in ('page-error', 'error', 'reject')]
    silent = [n for n in told if n not in answers]
    bad, short = check((n, m, answers[n], judge[n]) for n, m in told.items() if n in answers)
    empty = [(n, m['reason'], f"ante {judge[n]['ante']} round {judge[n]['round']} {m['state']}") for n, m in told.items()
             if m['command'] is None and m['counts'] is None]
    same = [n for n, m in told.items() if m['counts'] is not None]
    altered = [n for n in same if told[n]['counts'] != answers[max(k for k in answers if k < n)]]
    entries = lines(run, 'record.jsonl')
    ops = Counter((e['command'] or 'unknown').split()[0] for e in entries)
    by = Counter(e['by'] for e in entries)
    # After a pack the choices it opened with must still be known.
    after = sum(1 for n, m in told.items() if answers.get(n) and answers[n]['choices'] and not m['state'].endswith('_PACK'))
    loyal = [(judge[n]['loyalty']['shown'], counts['missed']) for n, counts in answers.items() if n in told and judge[n]['loyalty']]
    print(f'{Path(run).name}: pages {len(told)}, answered {len(answers)}, refused {len(refused)}, outside of the truth {len(bad)}, '
          f'below it after an empty start {len(short)} pages {short}')
    print('  commands', sum(ops.values()), dict(sorted(ops.items())), dict(by))
    print('  not met', sorted(OPS - set(ops)))
    print('  turned over', sum(len(m['turned']) for m in told.values()), '| no command, same counts', same, '| altered', altered)
    print('  choices known after a pack on', after, 'pages | loyalty shown, missed', [x for i, x in enumerate(loyal) if not i or loyal[i - 1] != x][:20])
    print('  from empty counts', len(empty), *(f'\n    page {n}: {why}, {where}' for n, why, where in empty))
    for m in refused:
        print('  refused', m)
    if silent:
        print('  no answer to pages', silent)
    for x in bad[:10]:
        print('  outside', x)
    unsettled = [(e['n'], e['command']) for e in entries if not e['settled']]
    print('  accepted without proof of settling', unsettled)
    return not bad and not altered and not refused and not silent and all(why in ALLOWED for _, why, _ in empty)


def same(one, two):
    def plain(run):
        return [{k: v for k, v in e.items() if k not in ('by', 'at')} for e in lines(run, 'record.jsonl')]
    a, b = plain(one), plain(two)
    different = [(x, y) for x, y in zip(a, b) if x != y]
    sides = [Counter(e['by'] for e in lines(run, 'record.jsonl')) for run in (one, two)]
    print(len(a), len(b), 'commands, different', len(different), sides, *different[:5])
    return len(a) == len(b) and not different and set(sides[0]) != set(sides[1])


if __name__ == '__main__':
    args = sys.argv[1:]
    good = same(*args[1:]) if args[0] == '--same' else all([audit(run) for run in args])
    raise SystemExit(0 if good else 1)
