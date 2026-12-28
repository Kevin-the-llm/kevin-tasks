"""Tests for the numbers that keep things in order."""

import unittest

from kevintasks.store.positions import position_after, spread_out


class PositionsTest(unittest.TestCase):
    def test_between_two(self):
        self.assertEqual(position_after(1024, 2048), 1536)

    def test_at_the_ends(self):
        self.assertEqual(position_after(None, None), 1024)
        self.assertEqual(position_after(None, 1024), 0)
        self.assertEqual(position_after(1024, None), 2048)

    def test_without_room(self):
        self.assertIsNone(position_after(5, 6))
        self.assertIsNone(position_after(-6, -5))
        self.assertIsNone(position_after(5, 5))

    def test_spreading_out_keeps_the_order(self):
        self.assertEqual(spread_out(["b", "a"]), {"b": 1024, "a": 2048})


if __name__ == "__main__":
    unittest.main()
