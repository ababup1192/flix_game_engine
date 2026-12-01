package crmath

// double-double（2 つの float64 で約 106 bit）の速い道。結果が丸めの境目から十分離れている時だけここで返し、
// 決められない稀な入力は big.Float の遅い道（crmath.go）へ落とす（Ziv の方式）。
// WhyNot: 速い道の答えは「遅い道と同じ丸め」が証明できた時だけ使う。誤差の上限は余裕を見て大きく取り、
// 取りこぼしは遅い道へ回すだけなので結果は変わらない（ddmath_test.go が遅い道と突き合わせる）。
// WhyNot: 積は float64() で包み、FMA は math.FMA で明示する。arm64 の a*b+c の自動 FMA 化で、
// 誤差なしの変換（twoSum・twoProd）が壊れて機種ごとに誤差の上限が変わるのを防ぐ。

import (
	"math"
	"math/big"
)

type dd struct{ h, l float64 }

func twoSumDD(a, b float64) (float64, float64) {
	s := float64(a + b)
	bb := float64(s - a)
	return s, float64(float64(a-float64(s-bb)) + float64(b-bb))
}

func fastTwoSum(a, b float64) (float64, float64) {
	s := float64(a + b)
	return s, float64(b - float64(s-a))
}

func twoProd(a, b float64) (float64, float64) {
	p := float64(a * b)
	return p, math.FMA(a, b, -p)
}

func ddAdd(x, y dd) dd {
	sh, sl := twoSumDD(x.h, y.h)
	th, tl := twoSumDD(x.l, y.l)
	c := float64(sl + th)
	vh, vl := fastTwoSum(sh, c)
	w := float64(tl + vl)
	zh, zl := fastTwoSum(vh, w)
	return dd{zh, zl}
}

func ddMul(x, y dd) dd {
	ch, cl1 := twoProd(x.h, y.h)
	tl0 := float64(x.l * y.l)
	tl1 := math.FMA(x.h, y.l, tl0)
	cl2 := math.FMA(x.l, y.h, tl1)
	cl3 := float64(cl1 + cl2)
	h, l := fastTwoSum(ch, cl3)
	return dd{h, l}
}

func ddNeg(x dd) dd { return dd{-x.h, -x.l} }

func bigToDD(z *big.Float) dd {
	h, _ := z.Float64()
	r := new(big.Float).SetPrec(z.Prec()).Sub(z, new(big.Float).SetFloat64(h))
	l, _ := r.Float64()
	return dd{h, l}
}

const kernelTerms = 16

// 級数の係数と π/2 の 3 分割は 640 bit の定数から作る（手で写さない）。
var (
	sinCoef, cosCoef [kernelTerms]dd // sin: (-1)^k/(2k+1)!、cos: (-1)^k/(2k)!（どちらも k=1..）
	pio2             [3]float64
)

func init() {
	fact := newF(640).SetInt64(1)
	for n := int64(1); n <= 2*kernelTerms+1; n++ {
		fact.Mul(fact, newF(640).SetInt64(n))
		c := newF(640).Quo(newF(640).SetInt64(1), fact)
		k := n / 2
		if k%2 == 1 {
			c.Neg(c)
		}
		if k < 1 || k > kernelTerms {
			continue
		}
		if n%2 == 1 {
			sinCoef[k-1] = bigToDD(c)
		} else {
			cosCoef[k-1] = bigToDD(c)
		}
	}
	half := newF(640).Quo(newF(640).Set(piBig), newF(640).SetInt64(2))
	for i := range pio2 {
		pio2[i], _ = half.Float64()
		half.Sub(half, new(big.Float).SetFloat64(pio2[i]))
	}
}

// 速い道で扱う範囲。外は遅い道。
const (
	ddMaxK   = 1 << 21
	ddMinAbs = 0x1p-60
)

// ddReduce は x = k·π/2 + r の r（|r| ≲ π/4）を double-double で返す。
func ddReduce(x float64) (r dd, k float64) {
	k = math.RoundToEven(float64(x * (2 / math.Pi)))
	if k == 0 {
		return dd{x, 0}, 0
	}
	a1, a2 := twoProd(k, pio2[0])
	s, e := twoSumDD(x, -a1)
	r = ddAdd(dd{s, e}, dd{-a2, 0})
	b1, b2 := twoProd(k, pio2[1])
	r = ddAdd(r, dd{-b1, -b2})
	return ddAdd(r, dd{-float64(k * pio2[2]), 0}), k
}

func sinKernel(r dd) dd {
	z := ddMul(r, r)
	p := sinCoef[kernelTerms-1]
	for i := kernelTerms - 2; i >= 0; i-- {
		p = ddAdd(sinCoef[i], ddMul(z, p))
	}
	return ddAdd(r, ddMul(r, ddMul(z, p)))
}

func cosKernel(r dd) dd {
	z := ddMul(r, r)
	p := cosCoef[kernelTerms-1]
	for i := kernelTerms - 2; i >= 0; i-- {
		p = ddAdd(cosCoef[i], ddMul(z, p))
	}
	return ddAdd(dd{1, 0}, ddMul(z, p))
}

// sinDD・cosDD は sin x・cos x の double-double と誤差の上限（絶対値）を返す。範囲外は ok=false。
func sinDD(x float64) (v dd, err float64, ok bool) { return sinCosDD(x, false) }
func cosDD(x float64) (v dd, err float64, ok bool) { return sinCosDD(x, true) }

func sinCosDD(x float64, wantCos bool) (v dd, err float64, ok bool) {
	if !(math.Abs(x) >= ddMinAbs) || math.Abs(x) >= ddMaxK*(math.Pi/2) {
		return dd{}, 0, false
	}
	r, k := ddReduce(x)
	q := int(math.Mod(math.Mod(k, 4)+4, 4))
	if wantCos {
		q = (q + 1) & 3 // cos x = sin(x + π/2)
	}
	if q&1 == 0 {
		v = sinKernel(r)
	} else {
		v = cosKernel(r)
	}
	if q >= 2 {
		v = ddNeg(v)
	}
	err = math.Abs(v.h) * 0x1p-88
	if k != 0 {
		err += 0x1p-95*(math.Abs(r.h)+0x1p-30) + 0x1p-130
	}
	return v, err, math.Abs(v.h) > 0x1p-900
}

// roundedIfSure は v ± err が同じ float64 に丸まる時だけその値を返す。
func roundedIfSure(v dd, err float64) (float64, bool) {
	err *= 1.001
	up := float64(v.h + float64(v.l+err))
	dn := float64(v.h + float64(v.l-err))
	if up == dn && up == v.h && !math.IsInf(up, 0) {
		return up, true
	}
	return 0, false
}
