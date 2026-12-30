"""Regression cases for the pinned booster animation trace exception."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from compare import difference


OPEN = ['action|13|open|@65||use_card', 'open|@65|p_buffoon_normal_2|nil']
SCALE = 'callback|after|card.lua:2320'
JUICE = 'callback|immediate|card.lua:2266'
REMOVE = 'callback|after|card.lua:2337'


class PackCallbacks(unittest.TestCase):
    def compare(self, expected, actual, prefix=OPEN, enabled=True):
        with TemporaryDirectory() as root:
            paths = [Path(root, name) for name in ('native', 'candidate')]
            for path, events in zip(paths, (expected, actual)):
                path.write_text('\n'.join(prefix + events) + '\n')
            return difference(*paths, pack_pair=enabled)

    def test_swap_preserves_following_removal(self):
        self.assertIsNone(self.compare([SCALE, JUICE, REMOVE], [JUICE, SCALE, REMOVE]))
        self.assertIn('R:5', self.compare([SCALE, JUICE, REMOVE], [JUICE, SCALE]))

    def test_both_callbacks_required_exactly_once(self):
        for events in ([SCALE], [JUICE], [JUICE, JUICE], [JUICE, SCALE, SCALE]):
            with self.subTest(events=events):
                self.assertIsNotNone(self.compare([SCALE, JUICE], events))

    def test_no_crossing_another_callback(self):
        for event in (REMOVE, 'callback|immediate|state_events.lua:950'):
            with self.subTest(event=event):
                self.assertIn('R:3', self.compare([SCALE, event, JUICE], [JUICE, event, SCALE]))

    def test_requires_verified_opening_of_same_pack(self):
        for prefix in ([], ['action|14|pick|@69||use_card'], OPEN[:1],
                       [OPEN[0], 'open|@66|p_arcana_normal_3|nil'], OPEN + ['boundary|13|open']):
            with self.subTest(prefix=prefix):
                self.assertIsNotNone(self.compare([SCALE, JUICE], [JUICE, SCALE], prefix))
        self.assertIsNotNone(self.compare([SCALE, JUICE], [JUICE, SCALE], enabled=False))


if __name__ == '__main__':
    unittest.main()
