import unittest

import web_bench


class WebSampleTest(unittest.TestCase):
    def setUp(self):
        self.result = dict(bench="tomori", n=30000, frames=300, cpu_frames=300,
                           frame_avg=16.67, frame_p50=16.6, frame_p95=17.5,
                           frame_p99=20, frame_max=30, over25=3, cpu_p95=12)
        self.data = dict(env=dict(backend="webgpu: test", canvas="1920x1080", devicePixelRatio=1),
                         viewport="1920x1080", cpuThrottle=1, results=[self.result])

    def test_stability_requires_both_rate_and_frame_pacing(self):
        for avg, slow, stable in [(16.67, 3, True), (16.67, 4, False), (17, 0, False)]:
            with self.subTest(avg=avg, slow=slow):
                self.result.update(frame_avg=avg, over25=slow)
                self.assertEqual(web_bench.summarize(self.data, 30000, 300)["stable"], stable)

    def test_reject_invalid_inputs(self):
        for record, key, value in [
            (self.data["env"], "backend", "webgl2"),
            (self.data["env"], "canvas", "1280x720"),
            (self.data["env"], "devicePixelRatio", 2),
            (self.data, "viewport", "1280x720"),
            (self.data, "cpuThrottle", 4),
            (self.result, "n", 25000),
            (self.result, "cpu_frames", 299),
            (self.result, "frames", 299),
            (self.result, "frame_p95", float("nan")),
            (self.result, "frame_max", float("inf")),
        ]:
            with self.subTest(key=key):
                original = record[key]
                record[key] = value
                with self.assertRaises(ValueError):
                    web_bench.summarize(self.data, 30000, 300)
                record[key] = original
