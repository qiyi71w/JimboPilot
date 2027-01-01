"""After runs of route Z: whether nobody helped, and whether the results and the plan say what the game did.

python3 tests/whole.py series <run>...        each Z-Long or Z-Quick; together no deck twice
python3 tests/whole.py single <run>...        each Z-Gold; at least one of them has to be won
python3 tests/whole.py joint <run> <run>      the two clients of one Z-Joint
"""
from collections import Counter
import contextlib
import io
import json
from pathlib import Path
import sys

import counts

RESULTS = dict(won='win', lost='loss')
REST = 3


def lines(path):
    return [json.loads(x) for x in path.read_text(encoding='utf-8').splitlines() if x]


def profile(run):
    """The game's own folder, on either system."""
    return next(p for p in (run / '游戏 数据/Balatro', run / '.local/share/love/Balatro') if p.exists())


def decides(command):
    return not command.startswith(('move_', 'sort '))


def counted(run, number):
    """The public counts: every page answered, nothing refused, never outside of the truth, and empty only as a run begins."""
    told = [m for m in lines(run / 'evidence/wire.jsonl') if m.get('op') == 'page' and m['command'] is None and m['counts'] is None]
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        good = counts.audit(run)
    if not good:
        yield 'the counts contradict the table:\n' + said.getvalue()
    if [m['reason'] for m in told] != ['start'] * number:
        yield f'counts began empty {[(m["n"], m["reason"]) for m in told]}, not once for each of {number} runs'


def entries(run):
    """The results that were filed, and the names of the runs that are still open."""
    folder = profile(run) / 'JimboPilot/records'
    filed = folder / '1.jsonl'
    return lines(filed) if filed.exists() else [], sorted(p.stem for p in folder.glob('1-*.jsonl'))


def agree(result, entry, mine, made):
    """One run as the game showed it, against its entry. `mine` are the commands that were accepted in it, `made` who gave them."""
    start, end = result
    expected = dict(result=RESULTS[end['result']], deck=start['deck'], stake=start['stake'], seed=start['seed'], round=end['round'],
                    ante=min(end['ante'], end['win_ante']) if end['result'] == 'won' else end['ante'], best=end['best'], made=made,
                    decisions=sum(decides(c['command']) for c in mine))
    for key, value in expected.items():
        if entry.get(key) != value:
            yield f'{entry["id"]}: {key} is {entry.get(key)} in the results, {value} in the game'


def alone(run, kind):
    """What is wrong with one client that was left to itself."""
    events = lines(run / 'evidence/events.jsonl')
    by = {name: [e for e in events if e['e'] == name] for name in {e['e'] for e in events}}
    get = lambda name: by.get(name, [])
    if (run / 'evidence/result').read_text(encoding='utf-8').strip() != 'ok':
        yield 'the driver did not end well'
    for e in get('stop') + get('fault') + get('error') + get('reject') + get('page-error'):
        yield f'stopped or refused: {e}'
    handed = get('handed')
    if len(handed) != 1 or not get('quiet'):
        yield f'handed over {len(handed)} times, seen to its end {len(get("quiet"))} times'
        return
    since = handed[0]['at']
    for e in get('input'):
        if e['at'] > since:
            yield f'somebody touched it: {e}'
    for e in get('command'):
        if e['by'] != 'auto' or e['command'] == '?':
            yield f'not done by full auto: {e}'
    for e in get('set'):
        if e['at'] > since and (e.get('unsaved') or e['mode'] != kind and e['at'] < get('result')[-1]['at']):
            yield f'paused or not saved on the way: {e}'

    started, ended = get('run'), get('result')
    order = (json.loads((run / 'evidence/trial.json').read_text(encoding='utf-8')).get('decks') or '').split(',') if kind == 'series' else ['b_red']
    if [e['deck'] for e in started] != order:
        yield f'the decks were {[e["deck"] for e in started]}, not {order}'
    if any(e['seeded'] or e['loaded'] or e['stake'] != 8 for e in started) or len({e['seed'] for e in started}) != len(started):
        yield 'a run with a seed of its own, twice the same one or on another stake'
    if [e['id'] for e in started] != [e['run'] for e in ended]:
        yield f'runs began {len(started)} times and ended {len(ended)} times'
    rows, left = entries(run)
    if [r['id'] for r in rows] != [e['id'] for e in started] or left:
        yield f'{len(started)} runs, but {len(rows)} results and {len(left)} open: {[r["id"] for r in rows]} {left}'

    plans = [e for e in get('plan') if e['at'] > since - 60 and 'plan' in e]
    for number, start in enumerate(started):
        mine = [e for e in get('command') if e['run'] == start['id']]
        end = next((e for e in ended if e['run'] == start['id']), None)
        entry = next((r for r in rows if r['id'] == start['id']), None)
        if not end or not entry:
            continue
        yield from agree((start, end), entry, mine, {'auto': len(mine)})
        clicks = sum(e['run'] == start['id'] for e in get('native'))
        if clicks != entry['decisions']:
            yield f'{start["id"]}: {clicks} buttons of the game for {entry["decisions"]} decisions'
        if entry['strategies'] != {'balanced': entry['decisions']} or entry.get('joined') or len(entry['packages']) != 1:
            yield f'{start["id"]}: {entry["strategies"]}, joined {entry.get("joined")}, {len(entry["packages"])} packages'
        thought = sum(e['run'] == start['id'] for e in get('thinking'))
        if entry['rollouts'] > thought:
            yield f'{start["id"]}: {entry["rollouts"]} rollouts in the results, {thought} begun'
        played = [e for e in get('set') if e.get('run') == start['id'] and e['mode'] == kind and e['speed'] and e['at'] <= end['at']]
        gap = 0 if kind == 'series' else .5
        if not played or any((e['speed'], e['gap'], e['strategy']) != (4, gap, 'balanced') for e in played):
            yield f'{start["id"]}: played with {played}'
        if kind == 'series':
            before = [p for p in plans if p['run'] == start['id'] and p['at'] < end['at']]
            after = [p for p in plans if p['run'] == start['id'] and p['at'] >= end['at']]
            last = number == len(started) - 1
            if {p['won'] + p['lost'] for p in before} != {number} or not last and {p['won'] + p['lost'] for p in after} != {number + 1}:
                yield f'{start["id"]}: the plan told {[p["won"] + p["lost"] for p in before + after]} done, in run {number + 1}'
            for p in before:
                file = json.loads(p['file'])
                if (file['run'], file['goal'], file['id'], file['last']) != (start['id'], len(order), entry.get('plan'), False) or p['broken']:
                    yield f'{start["id"]}: the plan is {p}'
            if number and start['at'] - ended[number - 1]['at'] < REST:
                yield f'{start["id"]}: began {start["at"] - ended[number - 1]["at"]:.1f} s after the one before'
        elif entry.get('plan'):
            yield 'a single run is part of a plan'
    if kind == 'series' and (len({p['plan'] for p in plans}) != 1 or list((profile(run) / 'JimboPilot').glob('plan-*'))):
        yield 'there was more than one plan, or it is still there'
    yield from counted(run, len(started))


def report(run):
    """What it took, run by run."""
    events = lines(run / 'evidence/events.jsonl')
    filed = {r['id']: r for r in entries(run)[0]}
    print(run.name)
    for start in (e for e in events if e['e'] == 'run'):
        mine = [e for e in events if e.get('run') == start['id']]
        end = next((e for e in mine if e['e'] == 'result'), None)
        asked = Counter(e['reason'] for e in mine if e['e'] == 'end')
        thought = sum(e['e'] == 'thinking' for e in mine)
        entry = filed.get(start['id'], {})
        took = (end or mine[-1])['at'] - start['at']
        print(f'  {start["deck"]:12} {start["seed"]:8} {(end or {}).get("result", "open"):5} ante {entry.get("ante", "?")} round {entry.get("round", "?")}'
              f' {took / 60:5.1f} min, {sum(e["e"] == "command" for e in mine)} commands, {thought} rollouts,'
              f' {asked["deadline"]} cut at the limit ({asked["deadline"] / max(1, thought):.0%}), {entry.get("waited", 0) / max(1, entry.get("timed", 0)):.2f} s each')


def joint(first, second):
    """One run through two clients: by hand, by single steps and in full auto."""
    for run in (first, second):
        if (run / 'evidence/result').read_text(encoding='utf-8').strip() != 'ok':
            yield f'{run.name} did not end well'
    events = [e for run in (first, second) for e in lines(run / 'evidence/events.jsonl')]
    started, ended = ([e for e in events if e['e'] == name] for name in ('run', 'result'))
    rows, left = entries(second)
    if [e['loaded'] for e in started] != [False, True] or len({e['id'] for e in started}) != 1 or len(ended) != 1 or len(rows) != 1 or left:
        yield f'{len(started)} starts, {len(ended)} ends, {len(rows)} results, open {left}'
        return
    mine = [e for e in events if e['e'] == 'command' and e['by'] != 'saved']
    made = dict(Counter(e['by'] for e in mine))
    if set(made) != {'player', 'step', 'auto'}:
        yield f'played by {made}'
    yield from agree((started[0], ended[0]), rows[0], mine, made)
    yield from counted(first, 1)


def main():
    kind, runs = sys.argv[1], [Path(x) for x in sys.argv[2:]]
    if kind == 'joint':
        faults = {'joint': list(joint(*runs))}
    else:
        faults = {run.name: list(alone(run, 'series' if kind == 'series' else 'auto')) for run in runs}
        decks = Counter(e['deck'] for run in runs for e in lines(run / 'evidence/events.jsonl') if e['e'] == 'run')
        if kind == 'series' and max(decks.values()) > 1:
            faults['together'] = [f'decks that came twice: {[d for d, n in decks.items() if n > 1]}']
        if kind == 'single' and not any(r['result'] == 'win' for run in runs for r in entries(run)[0]):
            faults['together'] = ['none of them was won']
    for run in runs:
        report(run)
    for name, found in faults.items():
        print(name, 'good' if not found else f'{len(found)} faults')
        for fault in found:
            print('  ', fault)
    raise SystemExit(any(faults.values()))


if __name__ == '__main__':
    main()
