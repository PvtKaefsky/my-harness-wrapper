import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))

from main import parse_args


class ParseArgsTest(unittest.TestCase):
    def test_min_length_defaults_to_one(self):
        self.assertEqual(parse_args(["notes.txt"]).min_length, 1)
