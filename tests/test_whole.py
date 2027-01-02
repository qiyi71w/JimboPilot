"""The judge of whole runs has to find what is wrong with made-up clients, and nothing wrong with them as they are."""
import contextlib
import io
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest import mock

import whole

LOOK = ['c_base', 14, 'Spades', '', '', 0]
PLAN = 'f' * 16
PACKAGE = dict(package='a-package', engine='e' * 64, sha256='5' * 64)
EPOCH = 1_800_000_000


class Client:
    """One client of route Z: what the driver, the package and the results write. Each run is a pair of deck and result."""
    def __init__(self, runs, mode='Long', start=0):
        self.trial = dict(route='Z', mode=mode, decks=','.join(deck for deck, _ in runs), build='/nowhere')
        self.result, self.plan = 'ok', False
        self.events, self.wire, self.judge, self.record, self.timing, self.rows = [], [], [], [], [], []
        self.at, self.n, self.asks, self.start = 10.0, 0, 0, start
        self.series = mode != 'Gold'
        self.add('input', what='mousepressed')
        self.add('notices', on=False)
        self.kind, self.gap = ('series', 0) if self.series else ('auto', .5)
        self.won = self.lost = 0
        for number, (deck, result) in enumerate(runs):
            if number:
                self.at += 3
                self.add('draw', deck=deck, offered=15)
                self.at += .8
            self.play(number, deck, result, len(runs))
        self.add('over')
        self.at += 10
        self.add('quiet')

    def add(self, what, /, **row):
        self.events.append(dict(e=what, at=self.at, **row))

    def time(self, *fields):
        self.timing.append([self.at, *fields])

    def told(self, name, goal):
        file = json.dumps(dict(id=PLAN, run=name, goal=goal, last=False, seconds=0, v=1))
        self.add('plan', plan=PLAN, run=name, goal=goal, last=False, won=self.won, lost=self.lost, broken=0, file=file)

    def page(self, name, command, ask, thinks=False):
        """A new page, and with `ask` the advice for it. Returns how long that took."""
        self.n += 1
        began = self.at
        self.wire.append(dict(op='page', n=self.n, game=name, command=command, counts=None, turned=[], reason='' if command else 'start',
                              state='SELECTING_HAND' if command else 'BLIND_SELECT', again=False))
        self.judge.append(dict(n=self.n, ante=1, round=1, state='', pack_choices=None, loyalty=None, rows=[dict(look=LOOK, marked=0, total=1)]))
        self.time('sent', 'page', name, self.n)
        self.at += .01
        self.wire.append(dict(v=1, event='page', game=name, n=self.n, counts=dict(v=1, missed=0)))
        if not ask:
            return 0
        self.asks += 1
        self.wire.append(dict(op='ask', page=self.n, previous=command))
        self.time('sent', 'ask', name, self.n, self.asks)
        self.at += .02
        self.time('heard', 'immediate', self.asks)
        if thinks:
            self.time('heard', 'thinking', self.asks)
            self.add('thinking', run=name, id=self.asks)
            self.at += .6
        self.time('heard', 'end', self.asks, 'complete')
        self.add('end', run=name, id=self.asks, reason='complete' if thinks else 'not_triggered')
        return self.at - began

    def play(self, number, deck, result, goal):
        name = f'{self.start + number + 1:016x}'
        seed, began, waited = f'SEED{self.start + number}', self.at, 0
        self.add('run', id=name, deck=deck, stake=8, seed=seed, seeded=False, loaded=False, time=EPOCH + int(self.at))
        if number:
            self.add('set', run=name, mode=self.kind, kind=self.kind, speed=0, gap=self.gap, strategy='balanced')
        if self.series:
            self.told(name, goal)
        self.at += .2
        self.add('set', run=name, mode=self.kind, kind=self.kind, speed=4, gap=self.gap, strategy='balanced')
        if not number:
            self.at += .1
            self.add('handed', kind=self.kind)
        for command, before, ask, thinks in (('select', None, True, False), ('move_hand 0 1', 'select', True, True), ('play 1', 'move_hand 0 1', False, False)):
            waited += self.page(name, before, ask, thinks)
            self.at += .5
            if whole.decides(command):
                self.add('native', run=name, name='a button', speed=4)
            self.at += .1
            self.add('command', run=name, command=command, by='auto')
            self.record.append(dict(n=self.n, command=command, by='auto', at=self.at, turned=[], settled=True))
        self.at += 1
        filed = self.at
        row = dict(v=1, id=name, deck=deck, stake=8, seed=seed, ante=1, round=1, best=16, result=whole.RESULTS[result], made=dict(auto=3),
                   decisions=2, rollouts=1, timed=2, waited=waited, strategies=dict(balanced=2), packages=[dict(PACKAGE)], joined=None,
                   started=EPOCH + int(began), seconds=filed - began, ended=EPOCH + int(filed), at=EPOCH + int(filed))
        del row['joined']
        if self.series:
            row['plan'] = PLAN
        if result == 'lost':
            row['blind'] = 'bl_small'
        self.rows.append(row)
        self.won += result == 'won'
        self.lost += result == 'lost'
        # A win is in the results before the game shows its page, a loss together with it.
        if result == 'won' and self.series:
            self.told(name, goal)
        self.at += 1.7 if result == 'won' else 0
        self.add('result', run=name, result=result, ante=1, round=1, best=16, win_ante=8, blind='bl_small')
        if result == 'lost' and self.series:
            self.told(name, goal)
        self.add('set', run=name, mode=self.kind, kind=self.kind, speed=0, gap=self.gap, strategy='balanced')

    def all(self, name):
        return [e for e in self.events if e['e'] == name]

    def insert(self, where, **row):
        """An event right before the first one of this name after the grant."""
        since = next(i for i, e in enumerate(self.events) if e['e'] == 'set')
        i = next(i for i, e in enumerate(self.events) if i > since and e['e'] == where)
        self.events.insert(i, dict(row, at=self.events[i]['at']))

    def later(self, seconds, since):
        """Everything from one event on happens later."""
        begun = False
        for e in self.events:
            begun |= e is since
            e['at'] += seconds if begun else 0

    def write(self, run):
        game = run / '.local/share/love/Balatro/JimboPilot'
        (game / 'records').mkdir(parents=True)
        (game / 'packages/a').mkdir(parents=True)
        (game / 'packages/a/manifest.json').write_text(json.dumps(PACKAGE))
        mod = run / '.local/share/love/Mods/JimboPilot'
        mod.mkdir(parents=True)
        (mod / 'main.lua').write_text('the mod')
        (run / 'evidence').mkdir()
        (game / 'records/1.jsonl').write_text(''.join('\n' + json.dumps(row) for row in self.rows))
        for name in ('events', 'wire', 'judge', 'record'):
            (run / f'evidence/{name}.jsonl').write_text('\n'.join(json.dumps(row) for row in getattr(self, name)))
        (run / 'evidence/timing').write_text('\n'.join('\t'.join(['1', *map(str, row)]) for row in self.timing))
        if self.result:
            (run / 'evidence/result').write_text(self.result)
        (run / 'evidence/trial.json').write_text(json.dumps(self.trial))
        if self.plan:
            (game / 'plan-1.jsonl').write_text('{}')


def both():
    return Client([('b_red', 'won'), ('b_blue', 'lost')])


class Alone(unittest.TestCase):
    def faults(self, change=None, client=both):
        made = client()
        if change:
            change(made)
        with TemporaryDirectory() as root:
            made.write(Path(root))
            return '\n'.join(whole.alone(Path(root)))

    def found(self, text, change=None, **more):
        self.assertIn(text, self.faults(change, **more))

    def test_nothing_wrong(self):
        for results in ('won lost', 'lost won', 'lost lost', 'won won'):
            with self.subTest(results=results):
                self.assertEqual(self.faults(client=lambda: Client(list(zip(('b_red', 'b_blue'), results.split())))), '')
        self.assertEqual(self.faults(client=lambda: Client([('b_red', 'won')], 'Gold')), '')
        for row in both().rows:
            self.assertTrue(whole.readable(row))

    def test_a_win_that_is_counted_after_its_page(self):
        def late(c):
            plan = c.all('plan')[1]
            c.events.remove(plan)
            result = c.all('result')[0]
            plan['at'] = result['at']
            c.events.insert(c.events.index(result) + 1, plan)
            c.rows[0]['seconds'] = plan['at'] - c.all('run')[0]['at']
            c.rows[0]['ended'] = c.rows[0]['at'] = EPOCH + int(plan['at'])
        self.assertEqual(self.faults(late), '')

    def test_a_run_is_missing(self):
        self.found('2 runs, but 1 results', lambda c: c.rows.pop())

        def never(c):
            name = c.rows.pop()['id']
            c.events = [e for e in c.events if e.get('run', e.get('id')) != name]
        self.found("the decks were ['b_red']", never)

    def test_a_run_is_there_twice(self):
        self.found('2 runs, but 3 results', lambda c: c.rows.append(dict(c.rows[0])))
        self.found('2 runs, but 3 results', lambda c: c.rows.append(dict(c.rows[0], id='a' * 16)))

    def test_somebody_helped(self):
        self.found('somebody touched it', lambda c: c.insert('end', e='input', what='mousepressed'))
        # Also before the driver says that it has let go.
        self.found('somebody touched it', lambda c: c.insert('handed', e='input', what='keypressed'))
        self.found('not done by full auto', lambda c: c.all('command')[0].update(by='player'))
        self.found("made is {'auto': 2, 'player': 1}", lambda c: c.rows[0].update(made=dict(auto=2, player=1)))

    def test_it_stopped(self):
        self.found('stopped or refused', lambda c: c.insert('end', e='fault', reason='gone'))
        self.found('stopped or refused', lambda c: c.insert('end', e='error', code='terminal'))
        self.found('paused or not saved', lambda c: c.insert('end', e='set', mode='manual', speed=0, strategy='balanced'))
        for said in ('timeout', None):
            self.found('the driver did not end well', lambda c: setattr(c, 'result', said))

    def test_the_counts_contradict_the_table(self):
        self.found('the counts contradict', lambda c: c.judge[1]['rows'][0].update(marked=1))
        self.found('counts began empty', lambda c: next(m for m in c.wire if m.get('command') == 'select').update(command=None, reason='hurried'))

    def test_a_page_is_missing(self):
        def without(c, n, *lists):
            for name in lists:
                setattr(c, name, [m for m in getattr(c, name) if m.get('n', m.get('page')) != n])
        last = both().n
        self.found(f'pages without an answer [{last}]', lambda c: c.wire.remove([m for m in c.wire if m.get('event') == 'page'][-1]))
        for n in (2, 3, last):
            with self.subTest(page=n):
                self.found(f'pages without a registration [{n}]', lambda c: without(c, n, 'wire'))
        # One in the middle that nobody tells of leaves a gap in the numbers.
        def nowhere(c):
            without(c, 3, 'wire', 'judge', 'record')
            c.timing = [t for t in c.timing if t[1:3] != ['sent', 'page'] or t[4] != 3]
        self.found('pages without a registration [3]', nowhere)
        self.found('nobody looked behind the cards of pages [3]', lambda c: without(c, 3, 'judge'))

    def test_results_and_game_differ(self):
        for key, value in dict(result='win', deck='b_green', seed='OTHER', round=2, ante=2, best=17, decisions=3, rollouts=0, timed=1,
                               blind='bl_big', packages=[dict(PACKAGE, engine='other')]).items():
            with self.subTest(key=key):
                self.found(f'{key} is {value} in the results', lambda c: c.rows[1].update({key: value}))
        for key in ('waited', 'seconds', 'started'):
            with self.subTest(key=key):
                self.found(f'{key} is', lambda c: c.rows[1].update({key: c.rows[1][key] + 5}))
        self.found('started, ended and at are', lambda c: c.rows[1].update(ended=c.rows[1]['ended'] + 5))
        self.found('2 buttons of the game for 1 decisions', lambda c: c.rows[1].update(decisions=1))
        self.found('blind is bl_big', lambda c: c.rows[0].update(blind='bl_big'))

    def test_an_entry_that_the_mod_cannot_read(self):
        for key in ('started', 'seconds', 'ended', 'waited', 'packages', 'strategies'):
            with self.subTest(key=key):
                self.found('would pass over this entry', lambda c: c.rows[0].pop(key))
        self.found('would pass over this entry', lambda c: c.rows[0].update(packages=[{}]))

    def test_how_it_was_set(self):
        def change(**row):
            return lambda c: [e for e in c.all('set') if e['speed'] == 4][-1].update(row)
        for row in (dict(speed=1), dict(speed=0), dict(gap=.5), dict(strategy='fast')):
            with self.subTest(**row):
                self.found('was done with', change(**row))
        self.found('was done with', lambda c: c.all('native')[-1].update(speed=1))
        self.found('a seed of its own', lambda c: c.all('run')[0].update(seeded=True))

    def test_the_pause_between_two_runs(self):
        self.found('s after the one before', lambda c: c.later(-2, c.all('draw')[0]))
        self.found('s after the one before', lambda c: c.later(4, c.all('draw')[0]))
        self.found('s later', lambda c: c.later(8, c.all('run')[1]))
        self.found('nobody saw its deck drawn', lambda c: c.events.remove(c.all('draw')[0]))

        def noticed(c):
            draw = c.all('draw')[0]
            c.later(40, draw)
            i = c.events.index(draw)
            c.events[i:i] = [dict(e='notices', on=True, at=draw['at'] - 42), dict(e='notices', on=False, at=draw['at'] - .1)]
        self.assertNotIn('s after the one before', self.faults(noticed))

    def test_the_plan(self):
        def count(i, **row):
            return lambda c: c.all('plan')[i].update(row)
        # Not counted, counted twice, counted the other way round, gone back, and wrong in the last run.
        for change in (count(1, won=0), count(1, won=2), count(1, won=0, lost=1), count(2, won=0), count(3, lost=0), count(3, lost=2)):
            self.found('the plan told', change)
        self.found('the plan told', lambda c: c.events.remove(c.all('plan')[3]))
        self.found('the plan is', lambda c: c.all('plan')[1].update(broken=1))
        self.found('counted at', lambda c: c.all('plan')[1].update(at=c.all('command')[0]['at']))
        self.found('it is still there', lambda c: setattr(c, 'plan', True))


class Together(unittest.TestCase):
    def faults(self, clients, kind='series', again=False, mod='the mod', strangers=()):
        with TemporaryDirectory() as root:
            runs = []
            for i, client in enumerate(clients):
                run = Path(root, 'another' if i in strangers else 'batch', f'client{i}')
                client.write(run)
                runs.append(run)
            own = Path(root, 'own/JimboPilot')
            own.mkdir(parents=True)
            (own / 'main.lua').write_text(mod)
            runs = runs[:1] * 3 if again else runs
            with mock.patch.object(whole, 'ROOT', Path(root, 'own')):
                found = '\n'.join(whole.whole(kind, runs))
                with mock.patch.object(whole.sys, 'argv', ['', kind, *map(str, runs)]), contextlib.redirect_stdout(io.StringIO()):
                    with self.assertRaises(SystemExit) as left:
                        whole.main()
            return found, left.exception.code

    @staticmethod
    def long(*shares, mode='Long'):
        decks, out = sorted(whole.DECKS), []
        for share in shares:
            out.append(Client([(deck, 'lost') for deck in decks[:share]], mode, start=100 * len(out)))
            del decks[:share]
        return out

    @staticmethod
    def gold(*results, mode='Gold'):
        return [Client([('b_red', result)], mode, start=100 * i) for i, result in enumerate(results)]

    def good(self, *args, **more):
        self.assertEqual(self.faults(*args, **more), ('', False))

    def bad(self, text, *args, **more):
        found, code = self.faults(*args, **more)
        self.assertIn(text, found)
        self.assertTrue(code)

    def test_fifteen_runs(self):
        for shares in ((5, 5, 5), (8, 7), (7, 8), (15,), (3, 3, 3, 3, 3)):
            self.good(self.long(*shares))
        self.bad('not [3, 3, 3, 3, 3]', self.long(3, 3, 3, 3, 2))
        self.bad('not [3, 3, 3, 3, 3]', self.long(4, 3, 3, 3, 2))
        self.bad('not None', self.long(3, 3, 3, 3))
        self.bad('not [7, 8]', self.long(5, 5))
        self.bad('not [5, 5, 5]', self.long(5, 5, 4))
        self.bad('not [5, 5, 5]', self.long(6, 5, 4))
        self.bad('not None', self.long(4, 4, 4, 3))
        self.bad('the same client twice', self.long(5), again=True)
        self.bad("not ('Z', 'Long')", self.long(5, 5, 5, mode='Quick'))
        self.bad('another mod', self.long(5, 5, 5), mod='changed since')
        twice = self.long(5, 5)
        self.bad('missing', twice + [Client([(deck, 'lost') for deck in sorted(whole.DECKS)[:5]], start=900)])

    def test_three_single_runs(self):
        self.good(self.gold('won', 'lost', 'lost'), 'single')
        self.bad('none of them was won', self.gold('lost', 'lost', 'lost'), 'single')
        self.bad('not three clients', self.gold('won', 'lost'), 'single')
        self.bad('not three clients', self.gold('won', 'lost', 'lost', 'lost'), 'single')
        self.bad("not ('Z', 'Gold')", self.gold('won', 'lost') + self.gold('won', mode='Long'), 'single')

    def test_a_client_of_another_batch(self):
        for clients, kind in ((self.long(5, 5, 5), 'series'), (self.long(3, 3, 3, 3, 3), 'series'), (self.gold('won', 'lost', 'lost'), 'single')):
            for i in range(len(clients)):
                with self.subTest(kind=kind, clients=len(clients), stranger=i):
                    found, code = self.faults(clients, kind, strangers=[i])
                    self.assertRegex(found, rf'^\S+/another/client{i} is from another batch than \S+/batch$')
                    self.assertTrue(code)

    def test_one_client_failed(self):
        clients = self.long(5, 5, 5)
        clients[1].result = None
        self.assertTrue(self.faults(clients)[1])


class Joint(unittest.TestCase):
    """What a client that goes on with a saved run has to show of its counts."""
    def faults(self, change=None):
        client = Client([('b_red', 'won')], 'Gold')
        first = client.wire[0]
        first.update(again=True, command='play 1', reason='')
        client.judge.pop(0)
        client.record = [dict(r, n=r['n'] if r['n'] > 1 else None) for r in client.record]
        # The package says the counts of the saved page again.
        if change:
            change(client)
        with TemporaryDirectory() as root:
            client.write(Path(root))
            return '\n'.join(whole.counted(Path(root), 0))

    def test_it_goes_on(self):
        self.assertEqual(self.faults(), '')
        self.assertIn('the counts contradict', self.faults(lambda c: c.judge[0]['rows'][0].update(marked=1)))
        self.assertIn('without an answer', self.faults(lambda c: c.wire.remove([m for m in c.wire if m.get('event') == 'page'][-1])))
        self.assertIn('counts began empty', self.faults(lambda c: c.wire[3].update(command=None)))


if __name__ == '__main__':
    unittest.main()
