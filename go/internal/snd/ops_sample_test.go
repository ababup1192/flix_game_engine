package snd

import (
	"math"
	"slices"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/opreg"
)

func TestSampleEdges(t *testing.T) {
	a := opreg.Args{"id": "wood01", "speed": 1., "amp": 1., "ms": 1000.}
	src, err := sampleClip(a)
	if err != nil {
		t.Fatal(err)
	}
	ctx := &rctx{rate: float64(src.Rate)}
	for _, rev := range []bool{true, false} {
		a["reverse"] = rev
		out, err := genSample(ctx, a)
		if err != nil {
			t.Fatal(err)
		}
		x := out.ch[0]
		for i, v := range x {
			if (i == 0 || i == len(x)-1 || i >= src.Frames()-1) && v != 0 {
				t.Fatalf("末尾または頭で不連続 %d", i)
			}
			if i > src.Rate/100 && i < min(len(x), src.Frames())-src.Rate/100 {
				j := i
				if rev {
					j = src.Frames() - 1 - i
				}
				if v != src.Chans[0][j] {
					t.Fatalf("等速再生が不一致 %d", i)
				}
			}
		}
	}
}

func TestSamplePathRejected(t *testing.T) {
	if _, err := sampleClip(opreg.Args{"id": "../wood01"}); err == nil {
		t.Fatal("素材 ID 以外を受理")
	}
}

func TestSampleAntiAlias(t *testing.T) {
	x := make([]float64, 500)
	for i := range x {
		x[i] = 1 - 2*float64(i%2)
	}
	if math.Abs(readSinc(x, sampleWindow(), 200, 2)) > .005 {
		t.Fatal("倍速再生時の折り返し")
	}
}

func TestGrainsSeed(t *testing.T) {
	render := func(seed float64) []float64 {
		out, err := genGrains(&rctx{rate: 48000}, opreg.Args{"id": "wood01", "speed": 1., "amp": .8, "ms": 330., "grain_ms": 65., "density": 48., "spread": .6, "seed": seed})
		if err != nil {
			t.Fatal(err)
		}
		return out.ch[0]
	}
	x := render(7)
	if !slices.Equal(x, render(7)) || slices.Equal(x, render(8)) || x[0] != 0 || x[len(x)-1] != 0 {
		t.Fatal("粒子の再現性または端の処理")
	}
}

func TestTransientLinked(t *testing.T) {
	l, r := make([]float64, 4800), make([]float64, 4800)
	for i := range l {
		l[i], r[i] = .2, .1
	}
	_, err := mixTransient(&rctx{rate: 48000}, sig{ch: [][]float64{l, r}}, opreg.Args{"attack": 6., "sustain": -3.})
	if err != nil {
		t.Fatal(err)
	}
	if l[0] <= .3 || l[len(l)-1] >= .2 || l[0] != 2*r[0] {
		t.Fatal("アタックと持続のゲインか定位が不正")
	}
}

func TestLimiterLookahead(t *testing.T) {
	l := make([]float64, 4800)
	for i := range l {
		l[i] = .25
	}
	l[500] = 1
	r := slices.Clone(l)
	x, err := mixLimiter(&rctx{rate: 48000}, sig{ch: [][]float64{l, r}}, opreg.Args{"ceiling_db": -6., "lookahead_ms": 2., "release_ms": 10.})
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(x.ch[0], x.ch[1]) || l[499] >= .25 || l[1000] != .25 || math.Abs(dBFS(slices.Max(l))+6) > .001 {
		t.Fatal("ピーク制御・先読み・復帰または左右連動に失敗")
	}
}
