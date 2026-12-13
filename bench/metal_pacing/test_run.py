import unittest

import run


def sample(intervals, work=3_000_000):
    start = 0
    lines = []
    for i, dt in enumerate(intervals + [0]):
        lines.append(f"frame {i} {work} {start}")
        start += dt
    return lines + ["finished"]


class PacingTest(unittest.TestCase):
    def test_warmup_and_no_partial_windows(self):
        # The first ten intervals and the short final burst must not win by themselves.
        lines = sample([4_000_000] * 10 + [10_000_000] * 44 + [5_000_000] * 5)
        result = run.summarize(lines, False)
        self.assertAlmostEqual(result["best_10_fps"], 10_000 / 75)
        self.assertAlmostEqual(result["fps"], 49_000 / 465)
        self.assertNotIn("excess_ms", result)

    def test_late_work_does_not_count_as_oversleep(self):
        result = run.summarize(sample([21_000_000] * 59, work=20_000_000), True)
        self.assertEqual((result["over_60hz_budget"], result["excess_ms"]), (49, 1.0))

    def test_reject_incomplete_duplicate_or_too_fast(self):
        lines = sample([run.PERIOD] * 59)
        for bad in (lines[:-1], lines[:-2] + ["finished"],
                    lines[:15] + [lines[14]] + lines[16:], sample([8_000_000] * 59)):
            with self.assertRaises(ValueError):
                run.summarize(bad, True)


if __name__ == "__main__":
    unittest.main()
