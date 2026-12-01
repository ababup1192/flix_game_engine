package crmath

import (
	"math"
	"math/big"
	"math/rand"
	"os"
	"runtime"
	"strconv"
	"sync"
	"testing"
)

// 速い道と遅い道（big.Float）が bit で同じ結果を返すことと、速い道が名乗る誤差の上限が実際の誤差以上であることを見る。
// 点の数は -short で軽く、普段は 20 万、FGE_CRMATH_POINTS で増やす（リリース前に数百万を手元で流した）。

func points() int {
	if s := os.Getenv("FGE_CRMATH_POINTS"); s != "" {
		if n, err := strconv.Atoi(s); err == nil {
			return n
		}
	}
	if testing.Short() {
		return 5000
	}
	return 200000
}

// sample は i 番目の試験の点。境目に近い点（π/2 の倍数のそば・2 の累乗・大きな値）を混ぜる。
func sample(rng *rand.Rand) float64 {
	switch rng.Intn(7) {
	case 0:
		return (rng.Float64()*2 - 1) * 10
	case 1:
		return math.Ldexp(rng.Float64()+1, rng.Intn(84)-60) * float64(1-2*rng.Intn(2))
	case 2: // π/2 の倍数のそば
		k := float64(rng.Intn(1<<20) - 1<<19)
		x := k * (math.Pi / 2)
		for i := rng.Intn(5); i > 0; i-- {
			x = math.Nextafter(x, math.Inf(1-2*rng.Intn(2)))
		}
		return x
	case 3: // 台本の位相（2π·f·t）
		return 2 * math.Pi * float64(20+rng.Intn(8000)) * float64(rng.Intn(200000)) / 44100
	case 4:
		return float64(rng.Intn(2000000) - 1000000)
	case 5: // 速い道の範囲の縁
		return math.Ldexp(rng.Float64()+1, 21+rng.Intn(3)) * float64(1-2*rng.Intn(2))
	default:
		// WhyNot: 2^60 を超える値は試さない。遅い道は 192 bit の π で引数を小さくするので、それ以上は元から正しくない（速い道の範囲の外で、触っていない）
		return math.Ldexp(rng.Float64()+1, rng.Intn(120)-60) * float64(1-2*rng.Intn(2))
	}
}

func parallelPoints(n int, f func(rng *rand.Rand, m int)) {
	workers := min(runtime.GOMAXPROCS(0), 8)
	var wg sync.WaitGroup
	for w := 0; w < workers; w++ {
		wg.Add(1)
		go func(w int) {
			defer wg.Done()
			f(rand.New(rand.NewSource(int64(w)+1)), n/workers)
		}(w)
	}
	wg.Wait()
}

func TestSinCosFastPathMatchesBigFloat(t *testing.T) {
	var mu sync.Mutex
	fast, total := 0, 0
	parallelPoints(points(), func(rng *rand.Rand, m int) {
		lf, lt := 0, 0
		for i := 0; i < m; i++ {
			x := sample(rng)
			if math.IsNaN(x) || math.IsInf(x, 0) {
				continue
			}
			s, c := sinCosBig(x, mathPrec)
			wantS, wantC := toF64(s), toF64(c)
			if x == 0 {
				continue
			}
			lt++
			if got := Sin(x); got != wantS {
				t.Errorf("Sin(%v) = %v、遅い道は %v", x, got, wantS)
			}
			if got := Cos(x); got != wantC {
				t.Errorf("Cos(%v) = %v、遅い道は %v", x, got, wantC)
			}
			if v, e, ok := sinDD(x); ok {
				if _, sure := roundedIfSure(v, e); sure {
					lf++
				}
			}
		}
		mu.Lock()
		fast, total = fast+lf, total+lt
		mu.Unlock()
	})
	t.Logf("sin を速い道で決めた割合 %d / %d", fast, total)
}

func TestSinCosErrorBoundHolds(t *testing.T) {
	var mu sync.Mutex
	worst := 0.0
	parallelPoints(points()/4, func(rng *rand.Rand, m int) {
		lw := 0.0
		for i := 0; i < m; i++ {
			x := sample(rng)
			if math.IsNaN(x) || math.IsInf(x, 0) || x == 0 {
				continue
			}
			s, c := sinCosBig(x, 256)
			sv, se, sok := sinDD(x)
			cv, ce, cok := cosDD(x)
			for _, w := range []struct {
				name string
				v    dd
				e    float64
				ok   bool
				ref  *big.Float
			}{
				{"sin", sv, se, sok, s},
				{"cos", cv, ce, cok, c},
			} {
				if !w.ok {
					continue
				}
				diff := new(big.Float).SetPrec(256).Sub(w.ref, new(big.Float).SetPrec(256).Add(new(big.Float).SetFloat64(w.v.h), new(big.Float).SetFloat64(w.v.l)))
				d, _ := diff.Abs(diff).Float64()
				if d > w.e {
					t.Errorf("%s(%v): 実際の誤差 %g が名乗った上限 %g を超えた", w.name, x, d, w.e)
				}
				if w.e > 0 && d/w.e > lw {
					lw = d / w.e
				}
			}
		}
		mu.Lock()
		worst = math.Max(worst, lw)
		mu.Unlock()
	})
	t.Logf("実際の誤差 / 名乗った上限 の最大 %.3g", worst)
}

func BenchmarkSin(b *testing.B) {
	for i := 0; i < b.N; i++ {
		Sin(float64(i%100000) * 0.0137)
	}
}
