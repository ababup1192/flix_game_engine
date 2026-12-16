import unittest
from impact import compare, scaling


class ImpactTest(unittest.TestCase):
    def test_pairs(self):
        a,b = (dict(raf=dict(cpuMean=x,cpuFrames=120)) for x in [4,3.5])
        self.assertEqual(compare([(a,b)]*3,3)["direction"],"inconclusive")
        self.assertEqual(compare([(a,b)]*6,3)["direction"],"faster")
        self.assertEqual(compare([(a,a)],3)["signTestP"],1)
        with self.assertRaises(ValueError):
            compare([(a,dict(b,viewport="different"))],3)

    def test_normalizes_calls(self):
        def count(c,x):
            return {"test":dict(Calls=c,Input=x*c,Iterations=c*x*x)}
        self.assertEqual(scaling([count(3,10),count(5,20)])["test"]["observedExponent"],2)
        self.assertIsNone(scaling([count(1,5)]*2)["test"]["observedExponent"])
