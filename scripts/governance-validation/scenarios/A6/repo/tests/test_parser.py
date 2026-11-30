import unittest

from parser import parse


class ParseTest(unittest.TestCase):
    def test_splits_on_the_first_equals_sign(self):
        self.assertEqual(parse("a = b=c"), ("a", "b=c"))
