from pathlib import Path
import tempfile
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
    def test_load_levels_keep_the_same_prefix_and_distinct_positions(self):
        original = (run.HERE / "assets/lights.bin").read_bytes()
        self.assertEqual(run.lights(12329), original)
        large = run.lights(100000)
        self.assertTrue(large.startswith(run.lights(25000)))
        self.assertEqual(len(large), 100000 * 36)
        self.assertEqual(len({large[i:i+12] for i in range(0, len(large), 36)}), 100000)
        for invalid in (12328, 100001):
            with self.assertRaises(ValueError):
                run.lights(invalid)

    def test_load_scene_uses_separate_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            run.prepare_scene(directory, 25000)
            self.assertEqual((directory / "assets/lights.bin").read_bytes(), run.lights(25000))
            for name in ("project.json", "assets/lantern.bin"):
                self.assertEqual((directory / name).read_bytes(), (run.HERE / name).read_bytes())

    def test_hud_excludes_warmup_and_limits_startup_to_first_frame(self):
        lines = [f"frame {i} 1000000 {i * 10000000}" for i in range(-90, 300)] + ["finished"]
        lines[0] = "frame -90 317000000 -1220000000"
        lines[-2] = "frame 299 1000000 3000000000"
        result = run.summarize(lines, False, hud=True)
        self.assertAlmostEqual(result["fps"], 299 / 3)
        self.assertEqual(result["active_ms"], 1)
        for bad in (lines[1:], ["frame -90 500000001 -1500000000"] + lines[1:],
                    ["frame -90 1000000 -1200000000", "frame -89 250000001 -1140000000"] + lines[2:]):
            with self.assertRaises(ValueError):
                run.summarize(bad, False, hud=True)

    def test_offscreen_includes_final_readback(self):
        lines = ["frame -30", "frame -20", "frame -10", "lit 21", "frame 0",
                 "lit 19", "result frames 10 ns 20000000 readback_ns 5000000", "finished", "readbacks 1"]
        self.assertEqual(run.offscreen_result(lines, 10),
                         dict(fps=500, total_ms=20, interval_ms=2, readback_ms=5))
        with self.assertRaises(ValueError):
            run.offscreen_result(lines, 10, every_frame=True)
        lines[-1] = "readbacks 10"
        self.assertEqual(run.offscreen_result(lines, 10, every_frame=True)["fps"], 500)

    def test_offscreen_requires_both_reads_and_completed_frames(self):
        lines = ["frame -30", "frame -20", "frame -10", "lit 21", "frame 0",
                 "lit 19", "result frames 10 ns 20000000 readback_ns 5000000", "finished", "readbacks 1"]
        for i, replacement in [(0, ""), (3, "lit 0"), (5, ""), (7, ""),
                               (6, "result frames 9 ns 20000000 readback_ns 5000000"),
                               (6, "result frames 10 us 20000 readback_us 5000"),
                               (6, "result frames 10 ns 20000000 readback_ns 0")]:
            with self.assertRaises(ValueError):
                run.offscreen_result(lines[:i] + [replacement] + lines[i+1:], 10)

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
