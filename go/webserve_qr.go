package main

import "strings"

// 端末へ出す QR（鍵入りの URL は長く、手で打てない）。依存を足さない小さな符号化: バイトモード・誤り訂正 L・版 1〜10（URL なら約 270 字まで）。
// WhyNot: 版 11 以上は持たない — 鍵（24 字）と LAN の IP を足した URL は 100 字ほどで、版 10 に収まる。

type qrVersion struct{ blocks, ecc, data int }

// qrVersionsL は誤り訂正 L の版 1〜10（ブロック数・ブロックごとの訂正語数・データ語の合計）。
var qrVersionsL = [...]qrVersion{{}, {1, 7, 19}, {1, 10, 34}, {1, 15, 55}, {1, 20, 80}, {1, 26, 108},
	{2, 18, 136}, {2, 20, 156}, {2, 24, 194}, {2, 30, 232}, {4, 18, 274}}

// qrAlignment は版ごとの位置合わせ模様の中心の座標。
var qrAlignment = [...][]int{nil, nil, {6, 18}, {6, 22}, {6, 26}, {6, 30}, {6, 34}, {6, 22, 38}, {6, 24, 42}, {6, 26, 46}, {6, 28, 50}}

var qrExp, qrLog = qrGaloisTables()

func qrGaloisTables() (exp [512]byte, log [256]int) {
	x := 1
	for i := 0; i < 255; i++ {
		exp[i] = byte(x)
		log[x] = i
		x <<= 1
		if x&0x100 != 0 {
			x ^= 0x11D
		}
	}
	for i := 255; i < 512; i++ {
		exp[i] = exp[i-255]
	}
	return
}

func qrMul(a, b byte) byte {
	if a == 0 || b == 0 {
		return 0
	}
	return qrExp[qrLog[a]+qrLog[b]]
}

// qrRemainder は data の多項式を n 次の生成多項式で割った余り（誤り訂正語）。
func qrRemainder(data []byte, n int) []byte {
	gen := make([]byte, n)
	gen[n-1] = 1
	root := byte(1)
	for i := 0; i < n; i++ {
		for j := range gen {
			gen[j] = qrMul(gen[j], root)
			if j+1 < len(gen) {
				gen[j] ^= gen[j+1]
			}
		}
		root = qrMul(root, 2)
	}
	rem := make([]byte, n)
	for _, b := range data {
		f := b ^ rem[0]
		copy(rem, rem[1:])
		rem[n-1] = 0
		for i := range rem {
			rem[i] ^= qrMul(gen[i], f)
		}
	}
	return rem
}

type qrGrid struct {
	size int
	dark [][]bool
	fn   [][]bool
}

func (g *qrGrid) set(x, y int, dark bool) {
	g.dark[y][x], g.fn[y][x] = dark, true
}

func qrBit(v, i int) bool { return (v>>uint(i))&1 != 0 }

// qrEncode は s の QR の模様（true が黒）。入りきらなければ nil。
func qrEncode(s string) [][]bool {
	data := []byte(s)
	ver := 0
	for v := 1; v <= 10; v++ {
		head := 4 + 8
		if v >= 10 {
			head = 4 + 16
		}
		if (head+8*len(data)+7)/8 <= qrVersionsL[v].data {
			ver = v
			break
		}
	}
	if ver == 0 {
		return nil
	}
	info := qrVersionsL[ver]
	// ビット列: モード 0100・長さ・本文・終端・埋め
	var bits []bool
	add := func(v, n int) {
		for i := n - 1; i >= 0; i-- {
			bits = append(bits, qrBit(v, i))
		}
	}
	add(4, 4)
	if ver >= 10 {
		add(len(data), 16)
	} else {
		add(len(data), 8)
	}
	for _, b := range data {
		add(int(b), 8)
	}
	capBits := info.data * 8
	for i := 0; i < 4 && len(bits) < capBits; i++ {
		bits = append(bits, false)
	}
	for len(bits)%8 != 0 {
		bits = append(bits, false)
	}
	words := make([]byte, 0, info.data)
	for i := 0; i < len(bits); i += 8 {
		var w byte
		for j := 0; j < 8; j++ {
			w <<= 1
			if bits[i+j] {
				w |= 1
			}
		}
		words = append(words, w)
	}
	for pad := byte(0xEC); len(words) < info.data; pad ^= 0xEC ^ 0x11 {
		words = append(words, pad)
	}
	// ブロックへ分け、訂正語を足し、交互に並べる
	short := info.blocks - info.data%info.blocks
	per := info.data / info.blocks
	var blocks, eccs [][]byte
	at := 0
	for i := 0; i < info.blocks; i++ {
		n := per
		if i >= short {
			n++
		}
		blk := words[at : at+n]
		at += n
		blocks = append(blocks, blk)
		eccs = append(eccs, qrRemainder(blk, info.ecc))
	}
	var final []byte
	for i := 0; i <= per; i++ {
		for _, b := range blocks {
			if i < len(b) {
				final = append(final, b[i])
			}
		}
	}
	for i := 0; i < info.ecc; i++ {
		for _, e := range eccs {
			final = append(final, e[i])
		}
	}

	size := 17 + 4*ver
	g := &qrGrid{size: size, dark: make([][]bool, size), fn: make([][]bool, size)}
	for i := range g.dark {
		g.dark[i], g.fn[i] = make([]bool, size), make([]bool, size)
	}
	for i := 0; i < size; i++ {
		g.set(6, i, i%2 == 0)
		g.set(i, 6, i%2 == 0)
	}
	finder := func(cx, cy int) {
		for dy := -4; dy <= 4; dy++ {
			for dx := -4; dx <= 4; dx++ {
				x, y := cx+dx, cy+dy
				if x < 0 || y < 0 || x >= size || y >= size {
					continue
				}
				d := max(abs(dx), abs(dy))
				g.set(x, y, d != 2 && d != 4)
			}
		}
	}
	finder(3, 3)
	finder(size-4, 3)
	finder(3, size-4)
	pos := qrAlignment[ver]
	for i, cy := range pos {
		for j, cx := range pos {
			if (i == 0 && j == 0) || (i == 0 && j == len(pos)-1) || (i == len(pos)-1 && j == 0) {
				continue
			}
			for dy := -2; dy <= 2; dy++ {
				for dx := -2; dx <= 2; dx++ {
					g.set(cx+dx, cy+dy, max(abs(dx), abs(dy)) != 1)
				}
			}
		}
	}
	g.formatBits(0) // 形式の領域を先に確保する（中身は後で mask ごとに書き直す）
	if ver >= 7 {
		rem := ver
		for i := 0; i < 12; i++ {
			rem = (rem << 1) ^ ((rem >> 11) * 0x1F25)
		}
		vb := ver<<12 | rem
		for i := 0; i < 18; i++ {
			a, b := size-11+i%3, i/3
			g.set(a, b, qrBit(vb, i))
			g.set(b, a, qrBit(vb, i))
		}
	}
	// データの語を、右下から 2 列ずつ蛇行して置く
	k := 0
	for right := size - 1; right >= 1; right -= 2 {
		if right == 6 {
			right = 5
		}
		for vert := 0; vert < size; vert++ {
			for j := 0; j < 2; j++ {
				x := right - j
				y := vert
				if ((right + 1) & 2) == 0 {
					y = size - 1 - vert
				}
				if !g.fn[y][x] && k < len(final)*8 {
					g.dark[y][x] = qrBit(int(final[k>>3]), 7-(k&7))
					k++
				}
			}
		}
	}
	best, bestScore := -1, 1<<30
	for m := 0; m < 8; m++ {
		g.mask(m)
		g.formatBits(m)
		if sc := g.penalty(); sc < bestScore {
			best, bestScore = m, sc
		}
		g.mask(m) // 戻す
	}
	g.mask(best)
	g.formatBits(best)
	return g.dark
}

func abs(a int) int {
	if a < 0 {
		return -a
	}
	return a
}

// formatBits は誤り訂正 L と mask の形式情報を 2 か所へ書く。
func (g *qrGrid) formatBits(mask int) {
	data := 1<<3 | mask
	rem := data
	for i := 0; i < 10; i++ {
		rem = (rem << 1) ^ ((rem >> 9) * 0x537)
	}
	bits := (data<<10 | rem) ^ 0x5412
	for i := 0; i <= 5; i++ {
		g.set(8, i, qrBit(bits, i))
	}
	g.set(8, 7, qrBit(bits, 6))
	g.set(8, 8, qrBit(bits, 7))
	g.set(7, 8, qrBit(bits, 8))
	for i := 9; i < 15; i++ {
		g.set(14-i, 8, qrBit(bits, i))
	}
	for i := 0; i < 8; i++ {
		g.set(g.size-1-i, 8, qrBit(bits, i))
	}
	for i := 8; i < 15; i++ {
		g.set(8, g.size-15+i, qrBit(bits, i))
	}
	g.set(8, g.size-8, true)
}

// mask は mask 番の模様でデータの模様を反転する（もう 1 回で戻る）。
func (g *qrGrid) mask(m int) {
	for y := 0; y < g.size; y++ {
		for x := 0; x < g.size; x++ {
			if g.fn[y][x] {
				continue
			}
			var inv bool
			switch m {
			case 0:
				inv = (x+y)%2 == 0
			case 1:
				inv = y%2 == 0
			case 2:
				inv = x%3 == 0
			case 3:
				inv = (x+y)%3 == 0
			case 4:
				inv = (x/3+y/2)%2 == 0
			case 5:
				inv = x*y%2+x*y%3 == 0
			case 6:
				inv = (x*y%2+x*y%3)%2 == 0
			default:
				inv = ((x+y)%2+x*y%3)%2 == 0
			}
			if inv {
				g.dark[y][x] = !g.dark[y][x]
			}
		}
	}
}

// penalty は読みにくさの点（小さい mask を選ぶ）: 同じ色の並び・2x2 のかたまり・finder に似た並び・黒の割合。
func (g *qrGrid) penalty() int {
	n, score := g.size, 0
	line := func(get func(i int) bool) {
		run := 1
		for i := 1; i <= n; i++ {
			if i < n && get(i) == get(i-1) {
				run++
				continue
			}
			if run >= 5 {
				score += 3 + run - 5
			}
			run = 1
		}
		pat := [2][]bool{{true, false, true, true, true, false, true, false, false, false, false}, {false, false, false, false, true, false, true, true, true, false, true}}
		for i := 0; i+11 <= n; i++ {
			for _, p := range pat {
				ok := true
				for j, v := range p {
					if get(i+j) != v {
						ok = false
						break
					}
				}
				if ok {
					score += 40
				}
			}
		}
	}
	for y := 0; y < n; y++ {
		yy := y
		line(func(i int) bool { return g.dark[yy][i] })
	}
	for x := 0; x < n; x++ {
		xx := x
		line(func(i int) bool { return g.dark[i][xx] })
	}
	darkCount := 0
	for y := 0; y < n; y++ {
		for x := 0; x < n; x++ {
			if g.dark[y][x] {
				darkCount++
			}
			if x+1 < n && y+1 < n && g.dark[y][x] == g.dark[y][x+1] && g.dark[y][x] == g.dark[y+1][x] && g.dark[y][x] == g.dark[y+1][x+1] {
				score += 3
			}
		}
	}
	total := n * n
	k := abs(darkCount*20-total*10)/total - 0
	score += k * 10
	return score
}

// qrText は s の QR を端末の 2 行を 1 行にする半ブロックの字で返す（白い字が明るい模様・暗い端末で読める向き）。
func qrText(s string) string {
	m := qrEncode(s)
	if m == nil {
		return "  （QR にするには URL が長すぎる）"
	}
	const quiet = 2
	n := len(m)
	at := func(x, y int) bool { // 黒か
		x, y = x-quiet, y-quiet
		return x >= 0 && y >= 0 && x < n && y < n && m[y][x]
	}
	var b strings.Builder
	for y := 0; y < n+2*quiet; y += 2 {
		b.WriteString("  ")
		for x := 0; x < n+2*quiet; x++ {
			top, bottom := !at(x, y), !at(x, y+1)
			switch {
			case top && bottom:
				b.WriteString("█")
			case top:
				b.WriteString("▀")
			case bottom:
				b.WriteString("▄")
			default:
				b.WriteString(" ")
			}
		}
		b.WriteString("\n")
	}
	return strings.TrimRight(b.String(), "\n")
}
