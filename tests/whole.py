"""After runs of route Z: whether nobody helped, and whether the results and the plan say what the game did.

python3 tests/whole.py single <run> <run> <run>   the whole of three Z-Gold: all count, and at least one of them has to be won
python3 tests/whole.py series <run>...            the whole of fifteen runs by one, two, three or five Z-Long, each deck once
python3 tests/whole.py client <run>...            any Z-Gold, Z-Long or Z-Quick by itself, which proves nothing about the whole
python3 tests/whole.py joint <run> <run>          the two clients of one Z-Joint
"""
from collections import Counter
import contextlib
import io
import json
from pathlib import Path
import re
import sys

import counts

ROOT = Path(__file__).resolve().parents[1]
RESULTS = dict(won='win', lost='loss')
DECKS = {'b_' + name for name in ('red blue yellow green black magic nebula ghost abandoned checkered zodiac painted anaglyph '
                                  'plasma erratic').split()}
# How many runs each client plays, by the number of clients.
SHARES = {1: [15], 2: [7, 8], 3: [5, 5, 5], 5: [3, 3, 3, 3, 3]}
# Seconds on the page that ends a run, for the rollout of the balanced strategy, and for the game to clear the screen.
REST, BUDGET, WIPE = 3, 1.5, 5


def lines(path):
    return [json.loads(x) for x in path.read_text(encoding='utf-8').splitlines() if x]


def profile(run):
    """The game's own folder, on either system."""
    return next(p for p in (run / '游戏 数据/Balatro', run / '.local/share/love/Balatro') if p.exists())


def trial(run):
    return json.loads((run / 'evidence/trial.json').read_text(encoding='utf-8'))


def well(run):
    """Whether the driver came to its end. A client that was cut off leaves no word."""
    said = run / 'evidence/result'
    return said.exists() and said.read_text(encoding='utf-8').strip() == 'ok'


def decides(command):
    return not command.startswith(('move_', 'sort '))


def timing(run):
    """What the driver saw on its way, as (seconds, what, the rest)."""
    for line in (run / 'evidence/timing').read_text(encoding='utf-8').splitlines():
        _, at, what, *rest = line.split('\t')
        yield float(at), what, rest


def counted(run, number):
    """The public counts: every page there, answered and never outside of the truth, and empty only as a run begins."""
    wire = lines(run / 'evidence/wire.jsonl')
    told = [m for m in wire if m.get('op') == 'page' and not m['again']]
    empty = [(m['n'], m['reason']) for m in told if m['command'] is None and m['counts'] is None]
    # A saved run begins with its last page, which the package is told of once more. The client before saw that one played.
    saved = set() if number else {m['n'] for m in wire if m.get('op') == 'page' and m['again']}
    there = {m['n'] for m in told} | saved
    # Three others know of the pages: the judge, the record of the commands, and what was seen to be sent.
    known = {m['n'] for name in ('judge', 'record') for m in lines(run / f'evidence/{name}.jsonl') if m['n'] is not None}
    known |= {int(rest[2]) for _, what, rest in timing(run) if what == 'sent' and rest[0] == 'page'}
    known |= {m['page'] for m in wire if m.get('op') == 'ask'}
    known |= set(range(min(known, default=1), max(known, default=0) + 1))
    if known != there:
        yield f'pages without a registration {sorted(known - there)}, unknown ones {sorted(there - known)}'
    unjudged = there - saved - {m['n'] for m in lines(run / 'evidence/judge.jsonl')}
    if unjudged:
        yield f'nobody looked behind the cards of pages {sorted(unjudged)}'
        return
    said = io.StringIO()
    with contextlib.redirect_stdout(said):
        good = counts.audit(run)
    if not good:
        yield 'the counts contradict the table:\n' + said.getvalue()
    silent = there - {m['n'] for m in wire if m.get('event') == 'page'}
    if silent:
        yield f'pages without an answer {sorted(silent)}'
    if [why for _, why in empty] != ['start'] * number:
        yield f'counts began empty {empty}, not once for each of {number} runs'


def entries(run):
    """The results that were filed, and the names of the runs that are still open."""
    folder = profile(run) / 'JimboPilot/records'
    filed = folder / '1.jsonl'
    return lines(filed) if filed.exists() else [], sorted(p.stem for p in folder.glob('1-*.jsonl'))


def readable(entry):
    """Whether results.lua takes this line for an entry with a result. It passes over any other."""
    number = lambda *names: all(type(entry.get(name)) in (int, float) for name in names)
    tally = lambda name: isinstance(entry.get(name), dict) and all(type(n) in (int, float) for n in entry[name].values())
    return (entry.get('v') == 1 and all(isinstance(entry.get(name), str) for name in ('id', 'deck', 'seed'))
            and number('stake', 'started', 'at', 'seconds', 'ante', 'round', 'best', 'decisions', 'timed', 'waited', 'rollouts', 'ended')
            and re.fullmatch('[0-9a-fA-F]{16}', entry['id']) is not None and tally('made') and tally('strategies')
            and entry.get('result') in ('win', 'loss', 'broken') and all(isinstance(entry.get(name, ''), str) for name in ('blind', 'origin', 'plan'))
            and isinstance(entry.get('packages'), list)
            and all(isinstance(p, dict) and all(isinstance(p.get(name), str) for name in ('package', 'engine', 'sha256')) for p in entry['packages']))


def identity(run):
    """What the package that the client was given says it is."""
    folder = next((profile(run) / 'JimboPilot/packages').glob('*/manifest.json'), None)
    if not folder:
        # Windows takes the link to it away with the client.
        build = trial(run)['build']
        folder = Path(f'/mnt/{build[0].lower()}', *build[3:].split('\\'), 'manifest.json') if build[1] == ':' else Path(build, 'manifest.json')
    manifest = json.loads(folder.read_text(encoding='utf-8'))
    return {name: manifest[name] for name in ('package', 'engine', 'sha256')}


def waits(run, commands):
    """By run, what stood behind its decisions: how many questions, how many rollouts, and the seconds until the advice that
    was taken. Out of the messages and when they came, not out of anything the mod made of them."""
    pages, asked, newest = {}, {}, []
    for at, what, rest in timing(run):
        if what == 'sent' and rest[0] == 'page':
            pages[rest[2]] = at
        elif what == 'sent' and rest[0] == 'ask':
            asked[rest[3]] = dict(start=pages[rest[2]], rollout=False)
        elif what == 'heard' and rest[0] in ('immediate', 'thinking', 'update', 'end') and rest[1] in asked:
            one = asked[rest[1]]
            if rest[0] == 'immediate':
                one['first'] = one['end'] = at
                newest.append(one)
            elif 'first' in one:
                one['end'] = min(at, one['first'] + BUDGET)
                one['rollout'] |= rest[0] == 'thinking'
    out = {}
    for command in commands:
        if not decides(command['command']):
            continue
        one = next((q for q in reversed(newest) if q['first'] <= command['at']), None)
        total = out.setdefault(command['run'], dict(timed=0, rollouts=0, waited=0))
        if one and not one.get('used'):
            one['used'] = True
            total['timed'] += 1
            total['rollouts'] += one['rollout']
            total['waited'] += one['end'] - one['start']
    return out


def agree(start, end, entry, mine, made):
    """One run as the game showed it, against its entry. `mine` are the commands that were accepted in it, `made` who gave them."""
    expected = dict(result=RESULTS[end['result']], deck=start['deck'], stake=start['stake'], seed=start['seed'], round=end['round'],
                    ante=min(end['ante'], end['win_ante']) if end['result'] == 'won' else end['ante'], best=end['best'], made=made,
                    decisions=sum(decides(c['command']) for c in mine))
    for key, value in expected.items():
        if entry.get(key) != value:
            yield f'{entry["id"]}: {key} is {entry.get(key)} in the results, {value} in the game'
    if not readable(entry):
        yield f'{entry["id"]}: results.lua would pass over this entry'


def measured(start, end, entry, behind, package):
    """The rest of an entry, for a run that one client played from its start to its end."""
    for key in ('timed', 'rollouts'):
        if entry[key] != behind[key]:
            yield f'{entry["id"]}: {key} is {entry[key]} in the results, {behind[key]} by the messages'
    if abs(entry['waited'] - behind['waited']) > .1 + .005 * behind['timed']:
        yield f'{entry["id"]}: waited is {entry["waited"]:.2f} in the results, {behind["waited"]:.2f} by the messages'
    if entry['packages'] != [package]:
        yield f'{entry["id"]}: packages is {entry["packages"]} in the results, {package} was given'
    # The game goes on for a moment between the blow that decides a run and the page that tells of it.
    late = end['at'] - start['at'] - entry['seconds']
    if not -.1 <= late <= (10 if end['result'] == 'won' else 2):
        yield f'{entry["id"]}: seconds is {entry["seconds"]:.1f} in the results, {end["at"] - start["at"]:.1f} by the clock'
    if entry['at'] != entry['ended'] or abs(entry['ended'] - entry['started'] - entry['seconds']) > 2:
        yield f'{entry["id"]}: started, ended and at are {entry["started"]}, {entry["ended"]} and {entry["at"]}, with {entry["seconds"]:.1f} seconds'
    if 'time' in start and abs(entry['started'] - start['time']) > 1:
        yield f'{entry["id"]}: started is {entry["started"]} in the results, {start["time"]} in the game'
    if 'blind' in end and entry.get('blind') != (end['blind'] if end['result'] == 'lost' else None):
        yield f'{entry["id"]}: blind is {entry.get("blind")} in the results, {end["blind"]} in the game'


def planned(number, start, end, entry, plans, before, last, goal):
    """The plan during one run. `before` are the wins and losses of the earlier ones. The run may be counted ahead of the
    page that ends it, as a win is, or after it."""
    own = [p for p in plans if p['run'] == start['id']]
    told = [(p['won'], p['lost']) for p in own]
    steps = [s for i, s in enumerate(told) if not i or s != told[i - 1]]
    after = (before[0] + (end['result'] == 'won'), before[1] + (end['result'] == 'lost'))
    if steps != [before, after]:
        yield f'{start["id"]}: the plan told {steps} won and lost, in run {number + 1}'
    else:
        counted_at = own[told.index(after)]['at']
        if not last <= counted_at <= end['at'] + 2 or end['at'] - counted_at > 10 or abs(counted_at - start['at'] - entry['seconds']) > .5:
            yield f'{start["id"]}: counted at {counted_at}, the last command at {last}, its end at {end["at"]}'
    for p in own:
        file = json.loads(p['file'])
        if (file['run'], file['goal'], file['id'], file['last']) != (start['id'], goal, entry.get('plan'), False) or p['broken']:
            yield f'{start["id"]}: the plan is {p}'
    return after


def rested(before, start, draws, notices):
    """From the page that ends a run to the next run: the pause, longer only while the game tells of something unlocked."""
    drawn = next((d['at'] for d in draws if before['at'] <= d['at'] <= start['at']), None)
    if drawn is None:
        return f'{start["id"]}: nobody saw its deck drawn'
    shown, since = 0, None
    for e in notices:
        if e['on'] and since is None:
            since = e['at']
        elif not e['on'] and since is not None:
            shown += max(0, min(e['at'], drawn) - max(since, before['at']))
            since = None
    if since is not None:
        shown += max(0, drawn - max(since, before['at']))
    pause, wipe = drawn - before['at'], start['at'] - drawn
    if not REST - .2 <= pause <= REST + shown + 1 or wipe > WIPE:
        return f'{start["id"]}: drawn {pause:.1f} s after the one before, {shown:.1f} of them with notices, and there {wipe:.1f} s later'


def alone(run):
    """What is wrong with one client that was left to itself."""
    given = trial(run)
    kind = 'auto' if given['mode'] == 'Gold' else 'series'
    events = lines(run / 'evidence/events.jsonl')
    get = lambda name: [e for e in events if e['e'] == name]
    if not well(run):
        yield 'the driver did not end well'
    for e in get('stop') + get('fault') + get('error') + get('reject') + get('page-error'):
        yield f'stopped or refused: {e}'
    settings, started, ended = get('set'), get('run'), get('result')
    granted = next((e['at'] for e in settings if e.get('kind') == kind), None)
    if granted is None or len(get('handed')) != 1 or not get('quiet') or not ended:
        yield f'granted at {granted}, handed over {len(get("handed"))} times, {len(ended)} runs ended, seen to its end {len(get("quiet"))} times'
        return
    # From the moment the permission counts, not from a mark of the driver's own.
    for e in get('input'):
        if e['at'] > granted:
            yield f'somebody touched it: {e}'
    for e in get('command'):
        if e['by'] != 'auto' or e['command'] == '?' or e['at'] < granted:
            yield f'not done by full auto: {e}'
    for e in settings:
        if e['at'] > granted and (e.get('unsaved') or e['mode'] != kind and e['at'] < ended[-1]['at']):
            yield f'paused or not saved on the way: {e}'

    order = (given.get('decks') or '').split(',') if kind == 'series' else ['b_red']
    if [e['deck'] for e in started] != order:
        yield f'the decks were {[e["deck"] for e in started]}, not {order}'
    if any(e['seeded'] or e['loaded'] or e['stake'] != 8 for e in started) or len({e['seed'] for e in started}) != len(started):
        yield 'a run with a seed of its own, twice the same one or on another stake'
    if [e['id'] for e in started] != [e['run'] for e in ended]:
        yield f'runs began {len(started)} times and ended {len(ended)} times'
    rows, left = entries(run)
    if [r['id'] for r in rows] != [e['id'] for e in started] or left:
        yield f'{len(started)} runs, but {len(rows)} results and {len(left)} open: {[r["id"] for r in rows]} {left}'
    if kind == 'series' and not (all('time' in e for e in started) and all('blind' in e for e in ended) and get('notices')):
        yield 'the driver did not write down the times, the blinds and the notices'

    behind, package = waits(run, get('command')), identity(run)
    plans = [e for e in get('plan') if 'plan' in e and e['at'] > granted - 1]
    done, previous = (0, 0), None
    for number, start in enumerate(started):
        end = next((e for e in ended if e['run'] == start['id']), None)
        entry = next((r for r in rows if r['id'] == start['id']), None)
        if not end or not entry:
            continue
        mine = [e for e in get('command') if e['run'] == start['id']]
        clicks = [e for e in get('native') if e['run'] == start['id']]
        yield from agree(start, end, entry, mine, {'auto': len(mine)})
        if not readable(entry) or not mine:
            continue
        yield from measured(start, end, entry, behind.get(start['id'], dict(timed=0, rollouts=0, waited=0)), package)
        if len(clicks) != entry['decisions']:
            yield f'{start["id"]}: {len(clicks)} buttons of the game for {entry["decisions"]} decisions'
        if entry['strategies'] != {'balanced': entry['decisions']} or entry.get('joined'):
            yield f'{start["id"]}: {entry["strategies"]}, joined {entry.get("joined")}'
        # How it was set whenever it did something.
        wanted = (kind, 4, 0 if kind == 'series' else .5, 'balanced')
        for e in clicks + mine:
            own = [s for s in settings if s['at'] <= e['at']][-1]
            if (own['mode'], own['speed'], own.get('gap'), own['strategy']) != wanted or e.get('speed', 4) != 4:
                yield f'{start["id"]}: {e} was done with {own}'
                break
        if kind == 'series':
            done = yield from planned(number, start, end, entry, plans, done, mine[-1]['at'], len(order))
            fault = previous and rested(previous, start, get('draw'), get('notices'))
            if fault:
                yield fault
        elif entry.get('plan'):
            yield 'a single run is part of a plan'
        previous = end
    if kind == 'series' and (len({p['plan'] for p in plans}) != 1 or list((profile(run) / 'JimboPilot').glob('plan-*'))):
        yield 'there was more than one plan, or it is still there'
    yield from counted(run, len(started))


def strange(run):
    """Files of the mod that are not those of this checkout. The libraries are built apart."""
    def files(folder):
        return {p.relative_to(folder).as_posix(): p.read_bytes() for p in folder.rglob('*') if p.is_file() and p.relative_to(folder).parts[0] != 'bin'}
    mod = next((p for p in (profile(run) / 'Mods/JimboPilot', run / '.local/share/love/Mods/JimboPilot') if p.exists()), None)
    ours, theirs = files(ROOT / 'JimboPilot'), files(mod) if mod else {}
    return sorted(name for name in ours.keys() | theirs.keys() if ours.get(name) != theirs.get(name))


def whole(kind, runs):
    """Whether these are all the runs that count, and no others."""
    if len({run.resolve() for run in runs}) != len(runs):
        yield 'the same client twice'
    # Another start of the same version proves nothing about this one.
    batches = Counter(run.resolve().parent for run in runs)
    batch = batches.most_common(1)[0][0]
    for run in runs:
        if run.resolve().parent != batch:
            yield f'{run} is from another batch than {batch}'
    modes = [(trial(run)['route'], trial(run)['mode']) for run in runs]
    wanted = ('Z', 'Gold' if kind == 'single' else 'Long')
    if set(modes) != {wanted}:
        yield f'the clients played {modes}, not {wanted}'
    for run in runs:
        other = strange(run)
        if other:
            yield f'{run.name} had another mod: {other}'
    ended = [[e for e in lines(run / 'evidence/events.jsonl') if e['e'] == 'result'] for run in runs]
    if kind == 'single':
        if [len(own) for own in ended] != [1, 1, 1]:
            yield f'{[len(own) for own in ended]} runs, not three clients with one each'
        if not any(e['result'] == 'won' for own in ended for e in own):
            yield 'none of them was won'
        return
    shares = sorted(len(own) for own in ended)
    if shares != SHARES.get(len(runs)):
        yield f'the clients played {shares} runs, not {SHARES.get(len(runs))}'
    decks = Counter()
    for run, own in zip(runs, ended):
        over = {e['run'] for e in own}
        decks.update(e['deck'] for e in lines(run / 'evidence/events.jsonl') if e['e'] == 'run' and e['id'] in over)
    if decks != Counter(DECKS):
        yield f'decks that are missing {sorted(DECKS - set(decks))}, came twice {sorted(d for d, n in decks.items() if n > 1)}, unknown {sorted(set(decks) - DECKS)}'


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
        took = (end or mine[-1])['at'] - start['at'] if mine else 0
        print(f'  {start["deck"]:12} {start["seed"]:8} {(end or {}).get("result", "open"):5} ante {entry.get("ante", "?")} round {entry.get("round", "?")}'
              f' {took / 60:5.1f} min, {sum(e["e"] == "command" for e in mine)} commands, {thought} rollouts,'
              f' {asked["deadline"]} cut at the limit ({asked["deadline"] / max(1, thought):.0%}), {entry.get("waited", 0) / max(1, entry.get("timed", 0)):.2f} s each')


def joint(first, second):
    """One run through two clients: by hand, by single steps and in full auto."""
    for run in (first, second):
        if not well(run):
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
    yield from agree(started[0], ended[0], rows[0], mine, made)
    yield from counted(first, 1)
    # It goes on with the counts that were saved.
    yield from counted(second, 0)


def main():
    kind, runs = sys.argv[1], [Path(x) for x in sys.argv[2:]]
    if kind not in ('single', 'series', 'client', 'joint') or not runs:
        raise SystemExit(__doc__)
    if kind == 'joint':
        faults = {'joint': list(joint(*runs))}
    else:
        faults = {run.name: list(alone(run)) for run in runs}
        if kind != 'client':
            faults['together'] = list(whole(kind, runs))
    for run in runs:
        report(run)
    for name, found in faults.items():
        print(name, 'good' if not found else f'{len(found)} faults')
        for fault in found:
            print('  ', fault)
    raise SystemExit(any(faults.values()))


if __name__ == '__main__':
    main()
