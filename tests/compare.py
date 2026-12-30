"""Check complete game traces. Only wall time and audited visual effects can vary."""
import argparse
import itertools
import json
from pathlib import Path
from statistics import mean


STEPS = {'M': 20, 'L': 7, 'X': 8, 'T': 3}


def rows(path):
    # Background refresh may move relative to the blind reset. Compare its
    # count per decision, and never move or drop the reset itself.
    colours = 0
    with path.open() as trace:
        for line, text in enumerate(trace, 1):
            if text == 'callback|immediate|state_events.lua:950\n':
                colours += 1
                continue
            if text.startswith('boundary|'):
                yield line, f'background|{colours}'
                colours = 0
            if text.startswith('pending|'):
                text = text.replace(',common_events.lua:272:ease', '')
            yield line, text.rstrip('\n')
    if colours:
        yield line, f'background|{colours}'


def difference(reference, candidate):
    for (i, a), (j, b) in itertools.zip_longest(rows(reference), rows(candidate), fillvalue=(None,None)):
        if a != b:
            return f'R:{i} {a} actual:{j} {b}'


def load(home):
    ev = home / 'evidence'
    trial = json.loads((ev/'trial.json').read_text())
    if (ev/'result').read_text() != 'ok':
        raise ValueError(f'Client failed: {home}')
    entries = [line.split('\t') for line in (ev/'timing').read_text().splitlines()]
    env = next(row[2:] for row in entries if row[1]=='environment')
    expected = ['1.0.1o-FULL', '1.0.0~BETA-1503a', '11.5', str(trial['native']), str(trial['fps'])]
    if env != expected or 'Lovely 0.9.0' not in (ev/'client.log').read_text():
        raise ValueError(f'Wrong environment: {home}')
    steps = [row for row in entries if row[1]=='ready']
    count = STEPS[trial['route']]
    if [int(row[2]) for row in steps] != list(range(count+1)):
        raise ValueError(f'Incomplete route: {home}')
    frames = sorted(float(row[3])*1000 for row in entries if row[1]=='frame')
    elapsed = sum(float(row[5]) for row in steps[1:])
    print(f'{home.name} jobs={trial["jobs"]} load={trial["load"][0]:.2f} frames={len(frames)} '
          f'ms(mean/p95/max)={mean(frames):.2f}/{frames[int(.95*len(frames))]:.2f}/{max(frames):.2f} '
          f'seconds={elapsed:.4f}')
    return trial, elapsed, ev/'trace'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('reference', type=Path)
    parser.add_argument('runs', type=Path, nargs='+')
    args = parser.parse_args()
    native, _, reference = load(args.reference)
    if native['mode'] != 'R':
        parser.error('Reference must be a native run')
    failed = False
    for run in args.runs:
        trial, _, trace = load(run)
        if trace.samefile(reference) or any(trial[k]!=native[k] for k in ('route','seed','fps')):
            parser.error('Expected independent runs on the same route, seed and FPS cap')
        diff = difference(reference, trace)
        if diff:
            print(diff)
            failed = True
        else:
            print('match')
    raise SystemExit(1 if failed else 0)


if __name__ == '__main__':
    main()
