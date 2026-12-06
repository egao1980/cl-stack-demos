"""The same tests as sample/tests/grades-test.lisp."""
import unittest

from grades import grade, safe_ratio


class GradeTest(unittest.TestCase):
    def test_grade(self):
        self.assertEqual(grade(95), "a")
        self.assertEqual(grade(80), "b")
        self.assertEqual(grade(60), "c")
        self.assertEqual(grade(10), "f")

    def test_safe_ratio(self):
        self.assertEqual(safe_ratio(6, 3), 2)
        self.assertEqual(safe_ratio(1, 2), 0.5)


if __name__ == "__main__":
    unittest.main()
