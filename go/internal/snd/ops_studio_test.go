package snd

import (
	"math"
	"slices"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/opreg"
)

func TestStudioWaves(t *testing.T) {
	c := &rctx{rate: 48000}
	for _, wave := range []string{"sine", "saw", "square", "triangle", "fm"} {
		t.Run(wave, func(t *testing.T) {
			out, err := genOsc(c, opreg.Args{"wave": wave, "ms": 20., "hz": 300., "to_hz": 14000., "amp": 1., "ratio": 2.1, "index": 4.})
			if err != nil {
				t.Fatal(err)
			}
			peak := slices.Max(out.ch[0])
			if !(peak > .8 && peak <= 1.001) {
				t.Fatalf("peak %g", peak)
			}
		})
	}
}

func TestStudioMaterials(t *testing.T) {
	c := &rctx{rate: 48000}
	for _, m := range []string{"wood", "steel", "glass", "stone", "rubber", "ceramic"} {
		t.Run(m, func(t *testing.T) {
			out, err := genModal(c, opreg.Args{"material": m, "hz": 520., "amp": .8, "ms": 150.})
			if err != nil {
				t.Fatal(err)
			}
			x := out.ch[0]
			if !(x[len(x)-1] == 0 && slices.Max(x) > .15) {
				t.Fatal("共振音か末尾のフェードが欠落")
			}
		})
	}
}

func TestStudioSeed(t *testing.T) {
	for _, kind := range []string{"pink", "brown", "white"} {
		t.Run(kind, func(t *testing.T) {
			noise := func(seed float64) []float64 {
				out, err := genColored(&rctx{rate: 48000}, opreg.Args{"kind": kind, "ms": 10., "seed": seed, "amp": .3})
				if err != nil {
					t.Fatal(err)
				}
				return out.ch[0]
			}
			x := noise(9)
			if !slices.Equal(x, noise(9)) || slices.Equal(x, noise(10)) {
				t.Fatal("seed と波形が対応しない")
			}
		})
	}
}

func TestStudioADSR(t *testing.T) {
	x, err := fxADSR(&rctx{rate: 1000}, []float64{1, 1, 1, 1, 1, 1, 1, 1}, opreg.Args{"attack_ms": 2., "decay_ms": 2., "sustain": .5, "release_ms": 2.})
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(x, []float64{0, .5, 1, .75, .5, .5, .25, 0}) {
		t.Fatal(x)
	}
}

func TestStudioEQ(t *testing.T) {
	x := make([]float64, 4800)
	for i := range x {
		x[i] = math.Sin(tau * float64(i) / 48)
	}
	y, err := fxEQ(&rctx{rate: 48000}, x, opreg.Args{"hz": 1000., "q": 2., "db": 6.})
	if err != nil {
		t.Fatal(err)
	}
	if peak := slices.Max(y[2400:]); math.Abs(peak-1.99526) > .0001 {
		t.Fatal(peak)
	}
}

func TestStudioCompressor(t *testing.T) {
	x := sig{ch: [][]float64{make([]float64, 4800), make([]float64, 4800)}}
	for i := range x.ch[0] {
		x.ch[0][i] = 1
		x.ch[1][i] = .25
	}
	y, err := mixCompressor(&rctx{rate: 48000}, x, opreg.Args{"threshold_db": -12., "ratio": 2., "attack_ms": 1., "release_ms": 20.})
	if err != nil {
		t.Fatal(err)
	}
	left, right := y.ch[0][4799], y.ch[1][4799]
	if math.Abs(left-.501187) > .00001 || right*4 != left {
		t.Fatal(left, right)
	}
}
