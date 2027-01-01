"""The judge of whole runs has to find what is wrong with a made-up series of two runs, and nothing wrong with it as it is."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import whole

LOOK = ['c_base', 14, 'Spades', '', '', 0]
COMMANDS = ('select', 'move_hand 0 1', 'play 1')
PLAN = 'f' * 16


def series():
    """Two lost runs of three commands each, as the driver, the package and the results write them."""
    events, wire, judge, record, rows = [dict(e='input', at=1)], [], [], [], []
    n = at = 0

    def add(what, **row):
        nonlocal at
        at += 1
        events.append(dict(e=what, at=at, **row))
    for number, deck in enumerate(('b_red', 'b_blue')):
        name, seed = f'{number + 1:016x}', f'SEED{number}'
        if number:
            at += 3
        add('run', id=name, deck=deck, stake=8, seed=seed, seeded=False, loaded=False)
        told = dict(plan=PLAN, run=name, goal=2, last=False, won=0, broken=0)
        file = json.dumps(dict(id=PLAN, run=name, goal=2, last=False, seconds=0, v=1))
        add('plan', lost=number, file=file, **told)
        add('set', run=name, mode='series', kind='series', speed=4, gap=0, strategy='balanced')
        if not number:
            add('handed', kind='series')
            add('set', run=name, mode='series', kind='series', speed=4, gap=0, strategy='balanced')
        for i, command in enumerate((None, *COMMANDS[:-1])):
            n += 1
            wire.append(dict(op='page', n=n, game=name, command=command, counts=None, turned=[], reason='' if command else 'start',
                             state='SELECTING_HAND' if i else 'BLIND_SELECT', again=False))
            wire.append(dict(v=1, event='page', game=name, n=n, counts=dict(v=1, missed=0)))
            judge.append(dict(n=n, ante=1, round=1, state='', pack_choices=None, loyalty=None, rows=[dict(look=LOOK, marked=0, total=1)]))
        for command in COMMANDS:
            add('command', run=name, command=command, by='auto')
            record.append(dict(n=n, command=command, by='auto', at=at, turned=[], settled=True))
            if not command.startswith('move'):
                add('native', run=name, name='a button')
        add('result', run=name, result='lost', ante=1, round=1, best=16, win_ante=8)
        add('plan', lost=number + 1, file=file, **told)
        rows.append(dict(v=1, id=name, deck=deck, stake=8, seed=seed, ante=1, round=1, best=16, result='loss', made=dict(auto=3), decisions=2,
                         rollouts=0, timed=2, waited=1, strategies=dict(balanced=2), packages=[{}], plan=PLAN))
    add('over')
    add('quiet')
    return dict(events=events, wire=wire, judge=judge, record=record, rows=rows)


class Alone(unittest.TestCase):
    def faults(self, change=None, result='ok', plan=False):
        data = series()
        if change:
            change(data)
        with TemporaryDirectory() as root:
            run = Path(root)
            folder = run / '.local/share/love/Balatro/JimboPilot'
            (folder / 'records').mkdir(parents=True)
            (run / 'evidence').mkdir()
            for name, rows in data.items():
                path = folder / 'records/1.jsonl' if name == 'rows' else run / f'evidence/{name}.jsonl'
                path.write_text(''.join('\n' + json.dumps(row) for row in rows))
            (run / 'evidence/wire.jsonl').write_text('\n'.join(json.dumps(row) for row in data['wire']))
            for name in ('judge', 'record'):
                (run / f'evidence/{name}.jsonl').write_text('\n'.join(json.dumps(row) for row in data[name]))
            (run / 'evidence/result').write_text(result)
            (run / 'evidence/trial.json').write_text(json.dumps(dict(decks='b_red,b_blue')))
            if plan:
                (folder / 'plan-1.jsonl').write_text('{}')
            return '\n'.join(whole.alone(run, 'series'))

    def found(self, text, change=None, **more):
        self.assertIn(text, self.faults(change, **more))

    @staticmethod
    def insert(data, where, **row):
        """An event right before the first one of this name after the run was handed over."""
        events = data['events']
        start = next(i for i, e in enumerate(events) if e['e'] == 'handed')
        i = next(i for i, e in enumerate(events) if i > start and e['e'] == where)
        events.insert(i, dict(row, at=events[i]['at'] - .5))

    def test_nothing_wrong(self):
        self.assertEqual(self.faults(), '')

    def test_a_run_is_missing(self):
        self.found('2 runs, but 1 results', lambda d: d['rows'].pop())
        name = f'{2:016x}'

        def never(d):
            d['events'] = [e for e in d['events'] if e.get('run', e.get('id')) != name]
            d['rows'].pop()
        self.found("the decks were ['b_red']", never)

    def test_a_run_is_there_twice(self):
        self.found('2 runs, but 3 results', lambda d: d['rows'].append(dict(d['rows'][0])))
        self.found('2 runs, but 3 results', lambda d: d['rows'].append(dict(d['rows'][0], id='a' * 16)))

    def test_somebody_helped(self):
        self.found('somebody touched it', lambda d: self.insert(d, 'command', e='input', what='mousepressed'))

        def player(d):
            next(e for e in d['events'] if e['e'] == 'command')['by'] = 'player'
        self.found('not done by full auto', player)
        self.found("made is {'auto': 2, 'player': 1}", lambda d: d['rows'][0].update(made=dict(auto=2, player=1)))

    def test_it_stopped(self):
        self.found('stopped or refused', lambda d: self.insert(d, 'command', e='fault', reason='gone'))
        self.found('stopped or refused', lambda d: self.insert(d, 'command', e='error', code='terminal'))
        self.found('paused or not saved', lambda d: self.insert(d, 'command', e='set', mode='manual', speed=0))
        self.found('the driver did not end well', result='timeout')

    def test_the_counts_contradict_the_table(self):
        self.found('the counts contradict', lambda d: d['judge'][1]['rows'][0].update(marked=1))
        self.found('the counts contradict', lambda d: d['wire'].pop())

        def anew(d):
            next(m for m in d['wire'] if m.get('command') == 'select').update(command=None, reason='hurried')
        self.found('counts began empty', anew)

    def test_results_and_game_differ(self):
        for key, value in dict(result='win', deck='b_green', seed='OTHER', round=2, ante=2, best=17, decisions=3).items():
            with self.subTest(key=key):
                self.found(f'{key} is {value} in the results', lambda d: d['rows'][1].update({key: value}))
        self.found('2 buttons of the game for 1 decisions', lambda d: d['rows'][1].update(decisions=1))

    def test_between_the_runs(self):
        def change(**row):
            return lambda d: [e for e in d['events'] if e['e'] == 'set'][-1].update(row)
        self.found('played with', change(speed=1))
        self.found('played with', change(gap=.5))
        self.found('played with', change(strategy='fast'))
        self.found('a seed of its own', lambda d: next(e for e in d['events'] if e['e'] == 'run').update(seeded=True))

        def soon(d):
            [e for e in d['events'] if e['e'] == 'run'][1]['at'] -= 3
        self.found('s after the one before', soon)

    def test_the_plan(self):
        def count(d):
            [e for e in d['events'] if e['e'] == 'plan'][2]['lost'] = 0
        self.found('the plan told', count)
        self.found('it is still there', plan=True)


if __name__ == '__main__':
    unittest.main()
