package px

import (
	"fmt"
	"image"
	"image/color"
	"math"
	"sort"
)

type sceneRegion struct {
	Material, Group, Line string
	Points                [][]int
	Cast                  []int
	Tilt                  []float64
	Volume                *float64
}

type materialRamp [4]color.RGBA
type sceneLighting struct {
	materials map[string]materialRamp
	x, y, z   float64
	flat      bool
}

func (s sceneSpec) lighting() (sceneLighting, error) {
	a := sceneLighting{materials: make(map[string]materialRamp), flat: s.Flat}
	d := s.Light
	if d == nil {
		d = []float64{-1, -1, 1}
	}
	if len(d) != 3 || d[2] <= 0 {
		return a, fmt.Errorf("light は [x,y,正のz] です")
	}
	n := math.Hypot(math.Hypot(d[0], d[1]), d[2])
	if math.IsInf(n, 0) {
		return a, fmt.Errorf("light が大きすぎます")
	}
	a.x, a.y, a.z = d[0]/n, d[1]/n, d[2]/n
	for _, k := range sortedKeys(s.Materials) {
		colors := s.Materials[k]
		if k == "" || len(colors) != 4 {
			return a, fmt.Errorf("materials %q に明・基本・影・最暗の4色が必要です", k)
		}
		var ramp materialRamp
		for i, v := range colors {
			c, e := sceneColor(v)
			if e != nil {
				return a, e
			}
			ramp[i] = c
		}
		a.materials[k] = ramp
	}
	return a, nil
}

// 頂点の行も塗り、水平な辺や細い先端が欠けないようにする。
func paintRegion(owner []int32, w, h int, pts [][]int, id int32, budget *int) error {
	if len(pts) < 3 {
		return fmt.Errorf("points は3点以上必要です")
	}
	lo, hi, left, right := h, -1, w, -1
	for i, p := range pts {
		if len(p) != 2 || p[0] < -8192 || p[0] > 16384 || p[1] < -8192 || p[1] > 16384 {
			return fmt.Errorf("points は範囲内の [x,y] で指定してください")
		}
		if i > 0 && pts[i-1][1] == p[1] {
			*budget -= int(math.Abs(float64(p[0] - pts[i-1][0])))
		}
		lo, hi = min(lo, p[1]), max(hi, p[1])
		left, right = min(left, p[0]), max(right, p[0])
	}
	*budget -= (hi - lo + 1) * (len(pts) + right - left + 1)
	if *budget < 0 {
		return fmt.Errorf("regions の描画量が上限を超えました")
	}
	xs := make([]int, 0, len(pts))
	for y := max(0, lo); y <= min(h-1, hi); y++ {
		xs = xs[:0]
		for i, p := range pts {
			q := pts[(i+1)%len(pts)]
			if p[1] > q[1] {
				p, q = q, p
			}
			if y == q[1] && q[0] >= 0 && q[0] < w {
				owner[y*w+q[0]] = id
			}
			if p[1] == y && q[1] == y {
				for x := max(0, min(p[0], q[0])); x <= min(w-1, max(p[0], q[0])); x++ {
					owner[y*w+x] = id
				}
			}
			if y >= p[1] && y < q[1] {
				xs = append(xs, int(math.Round(float64(p[0])+float64((q[0]-p[0])*(y-p[1]))/float64(q[1]-p[1]))))
			}
		}
		sort.Ints(xs)
		for i := 1; i < len(xs); i += 2 {
			for x := max(0, xs[i-1]); x <= min(w-1, xs[i]); x++ {
				owner[y*w+x] = id
			}
		}
	}
	return nil
}

type litPart struct {
	sceneRegion
	ramp           materialRamp
	volume, tx, ty float64
}

func (a sceneLighting) render(l sceneLayer, budget *int) (*image.RGBA, error) {
	w, h := l.W, l.H
	if len(l.Regions) == 0 || !validSceneSize(w, h) || l.Rows != nil || l.Colors != nil || l.Rects != nil || l.File != "" || l.Sprite != "" || l.Frame != "" {
		return nil, fmt.Errorf("regions は単独で正のサイズを指定してください")
	}
	owner := make([]int32, w*h)
	parts := make([]litPart, len(l.Regions)+1)
	for i, r := range l.Regions {
		ramp, ok := a.materials[r.Material]
		if !ok {
			return nil, fmt.Errorf("regions[%d] の素材 %q がありません", i, r.Material)
		}
		p := litPart{sceneRegion: r, ramp: ramp, volume: 1}
		if r.Volume != nil {
			p.volume = *r.Volume
		}
		if p.volume < 0 || p.volume > 2 {
			return nil, fmt.Errorf("regions[%d].volume は0〜2です", i)
		}
		if r.Tilt != nil {
			if len(r.Tilt) != 2 || math.Abs(r.Tilt[0]) > 1 || math.Abs(r.Tilt[1]) > 1 {
				return nil, fmt.Errorf("regions[%d].tilt は各成分が -1〜1 の [x,y] です", i)
			}
			p.tx, p.ty = r.Tilt[0], r.Tilt[1]
		}
		if r.Line != "" && r.Line != "shade" && r.Line != "none" {
			return nil, fmt.Errorf("regions[%d].line は shade か none です", i)
		}
		if r.Cast != nil && (len(r.Cast) != 2 || r.Cast[0] < -8192 || r.Cast[0] > 8192 || r.Cast[1] < -8192 || r.Cast[1] > 8192) {
			return nil, fmt.Errorf("regions[%d].cast は各成分が -8192〜8192 の [x,y] です", i)
		}
		parts[i+1] = p
		if e := paintRegion(owner, w, h, r.Points, int32(i+1), budget); e != nil {
			return nil, e
		}
	}
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	shadow := make([]bool, w*h)
	if !a.flat {
		for i, id := range owner {
			if c := parts[id].Cast; c != nil {
				x, y := i%w+c[0], i/w+c[1]
				if x >= 0 && x < w && y >= 0 && y < h && owner[y*w+x] < id {
					shadow[y*w+x] = true
				}
			}
		}
	}
	at := func(x, y int) int32 {
		if x < 0 || y < 0 || x >= w || y >= h {
			return 0
		}
		return owner[y*w+x]
	}
	for i, id := range owner {
		if id == 0 {
			continue
		}
		p := &parts[id]
		x, y := i%w, i/w
		// 近傍を複数の幅で調べ、細いパーツと広い面の両方で縁の傾きを出す。
		dx, dy := 0., 0.
		line := false
		for _, v := range [...]image.Point{{1, 0}, {-1, 0}, {0, 1}, {0, -1}} {
			other := at(x+v.X, y+v.Y)
			if other > id && parts[other].Line != "none" && (p.Group == "" || parts[other].Group != p.Group) {
				line = true
			}
			if a.flat || p.volume == 0 {
				continue
			}
			for _, d := range [...]int{1, 3, 6} {
				neighbor := at(x+v.X*d, y+v.Y*d)
				if neighbor != id {
					weight := 0.22
					if neighbor == 0 {
						weight = 0.38
					}
					dx += float64(v.X) * weight
					dy += float64(v.Y) * weight
				}
			}
		}
		tone := 1
		if !a.flat && p.volume > 0 {
			nx, ny := dx*p.volume+p.tx, dy*p.volume+p.ty
			light := (nx*a.x + ny*a.y + a.z) / math.Sqrt(1+nx*nx+ny*ny)
			if light > 0.82 {
				tone = 0
			} else if light < 0.36 {
				tone = 2
			}
			if shadow[i] {
				tone++
			}
		}
		if line {
			tone = 3
		}
		img.SetRGBA(x, y, p.ramp[tone])
	}
	return img, nil
}
