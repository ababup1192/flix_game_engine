package px

import (
	"fmt"
	"maps"
	"os"
	"slices"
	"strconv"
	"strings"

	"go.starlark.net/starlark"
	"go.starlark.net/starlarkstruct"
)

type partHit struct {
	Source string `json:"source"`
	Name   string `json:"part,omitempty"`
	Stage  string `json:"stage,omitempty"`
	Line   int32  `json:"line,omitempty"`
	X      int    `json:"x"`
	Y      int    `json:"y"`
	Symbol string `json:"symbol"`
	Row    string `json:"row,omitempty"`
}
type pickQuery struct {
	sprite, frame string
	x, y          int
	hits          map[*starlark.List]partHit
	stages        map[*starlark.List]partHit
	result        map[string]partHit
}

// 描画結果に編集用データを混ぜず、照会された1点だけを同じ台本から復元する。
func locate(root string, args []string) (any, error) {
	if len(args) != 6 {
		return nil, fmt.Errorf("%s", cmdHelps["locate"])
	}
	x, ex := strconv.Atoi(args[4])
	y, ey := strconv.Atoi(args[5])
	if ex != nil || ey != nil || x < 0 || y < 0 {
		return nil, fmt.Errorf("x y は0以上の整数です")
	}
	q := &pickQuery{sprite: args[2], frame: args[3], x: x, y: y, hits: map[*starlark.List]partHit{}, result: map[string]partHit{}}
	_, e := runStarQuery(root, args[1], starOptions{}, q)
	if e != nil {
		return nil, e
	}
	if len(q.result) != 1 {
		return nil, fmt.Errorf("該当する描画元は%d件です。sprite・frame・座標と px.parts または px.stage の使用箇所を確認してください", len(q.result))
	}
	return slices.Collect(maps.Values(q.result))[0], nil
}
func (q *pickQuery) written(path string, v starlark.Value) {
	delete(q.result, path)
	for _, k := range []string{"sprites", q.sprite, "frames", q.frame} {
		d, ok := v.(*starlark.Dict)
		if !ok {
			return
		}
		v, _, _ = d.Get(starlark.String(k))
	}
	list, ok := v.(*starlark.List)
	if !ok {
		return
	}
	if hit, found := q.hits[list]; found {
		q.result[path] = hit
	}
}

// stage observes only the queried pixel after each drawing pass. It cannot
// distinguish two passes painting the same colour, so report a colour change,
// never an editable part. Normal generation retains no canvas references.
func (st *starState) stage(th *starlark.Thread, b *starlark.Builtin, args starlark.Tuple, kwargs []starlark.Tuple) (starlark.Value, error) {
	var c *starlark.List
	var name string
	if err := starlark.UnpackArgs(b.Name(), args, kwargs, "canvas", &c, "name", &name); err != nil {
		return nil, err
	}
	if strings.TrimSpace(name) == "" {
		return nil, fmt.Errorf("px.stage: 工程名が空です")
	}
	q := st.query
	if q == nil || q.y >= c.Len() {
		return starlark.None, nil
	}
	var symbol string
	switch row := c.Index(q.y).(type) {
	case starlark.String:
		if q.x < row.Len() {
			symbol = string(row[q.x : q.x+1])
		}
	case *starlark.List:
		if q.x < row.Len() {
			symbol, _ = starlark.AsString(row.Index(q.x))
		}
	}
	if symbol == "." || len(symbol) != 1 {
		delete(q.stages, c)
	} else if symbol != q.stages[c].Symbol {
		if q.stages == nil {
			q.stages = make(map[*starlark.List]partHit)
		}
		pos := th.CallFrame(1).Pos
		q.stages[c] = partHit{Source: pos.Filename(), Stage: name, Line: pos.Line, X: q.x, Y: q.y, Symbol: symbol}
	}
	return starlark.None, nil
}

// A mutable grid can go straight from drawing to frame without joining each
// row in Starlark. Copy into the same validated snapshot as string rows.
func baseRow(v starlark.Value, w, y int, legend map[string]string) ([]byte, error) {
	var data []byte
	switch row := v.(type) {
	case starlark.String:
		if row.Len() == w {
			data = []byte(row)
		}
	case *starlark.List:
		if row.Len() == w {
			data = make([]byte, w)
			for x := range w {
				s, ok := starlark.AsString(row.Index(x))
				if !ok || len(s) != 1 {
					return nil, fmt.Errorf("base の (%d,%d) は1文字の色にしてください", x, y)
				}
				data[x] = s[0]
			}
		}
	}
	if len(data) != w {
		return nil, fmt.Errorf("base の行 %d の幅が一致しません", y)
	}
	for _, k := range data {
		if k != '.' && legend[string(k)] == "" {
			return nil, fmt.Errorf("base の色 %q がありません", k)
		}
	}
	return data, nil
}

func (st *starState) readParts(_ *starlark.Thread, b *starlark.Builtin, args starlark.Tuple, kwargs []starlark.Tuple) (starlark.Value, error) {
	var path string
	if e := starlark.UnpackArgs(b.Name(), args, kwargs, "path", &path); e != nil {
		return nil, e
	}
	clean, e := st.ReadPath(b.Name(), path)
	if e != nil {
		return nil, e
	}
	if st.books == nil {
		st.books = map[string]starlark.Value{}
	}
	if v := st.books[clean]; v != nil {
		return v, nil
	}
	root, e := os.OpenRoot(st.WorkRoot)
	if e != nil {
		return nil, e
	}
	defer root.Close()
	book, e := loadBook(root, clean)
	if e != nil {
		return nil, fmt.Errorf("%s: %w", clean, e)
	}
	legend := starlark.NewDict(len(book.legend))
	for _, key := range slices.Sorted(maps.Keys(book.legend)) {
		if e := legend.SetKey(starlark.String(key), starlark.String(book.legend[key])); e != nil {
			return nil, e
		}
	}
	parts := starlark.NewDict(len(book.parts))
	for _, key := range slices.Sorted(maps.Keys(book.parts)) {
		if e := parts.SetKey(starlark.String(key), partStrings(book.parts[key])); e != nil {
			return nil, e
		}
	}
	frame := func(_ *starlark.Thread, b *starlark.Builtin, args starlark.Tuple, kwargs []starlark.Tuple) (starlark.Value, error) {
		var w, h int
		var layers, base *starlark.List
		if e := starlark.UnpackArgs(b.Name(), args, kwargs, "w", &w, "h", &h, "layers", &layers, "base?", &base); e != nil {
			return nil, e
		}
		if w < 1 || h < 1 || w > 1024 || h > 1024 || layers.Len() > 4096 {
			return nil, fmt.Errorf("frame は縦横1〜1024px、4096部品までです")
		}
		st.pixelWork += w * h
		if st.pixelWork > 64<<20 {
			return nil, fmt.Errorf("frame の合成画素数が上限を超えました")
		}
		grid := make([][]byte, h)
		for y := range grid {
			if base == nil {
				grid[y] = []byte(strings.Repeat(".", w))
				continue
			}
			if base.Len() != h {
				return nil, fmt.Errorf("base の高さが一致しません")
			}
			row, err := baseRow(base.Index(y), w, y, book.legend)
			if err != nil {
				return nil, err
			}
			grid[y] = row
		}
		q := st.query
		var hit partHit
		if q != nil && base != nil && q.x < w && q.y < h {
			hit = q.hits[base]
			if last, ok := q.stages[base]; ok && string(grid[q.y][q.x]) == last.Symbol {
				hit = last
			}
		}
		for i := 0; i < layers.Len(); i++ {
			layer, ok := layers.Index(i).(starlark.Tuple)
			if !ok {
				return nil, fmt.Errorf("layers[%d] は (名前, x, y[, 左右反転]) です", i)
			}
			var name string
			var x, y int
			var flip bool
			if e := starlark.UnpackArgs("layer", layer, nil, "name", &name, "x", &x, "y", &y, "flip?", &flip); e != nil {
				return nil, e
			}
			rows, ok := book.parts[name]
			if !ok {
				return nil, fmt.Errorf("部品 %q がありません", name)
			}
			width := len(rows[0])
			st.pixelWork += len(rows) * width
			if st.pixelWork > 64<<20 {
				return nil, fmt.Errorf("frame の合成画素数が上限を超えました")
			}
			for dy, row := range rows {
				py := y + dy
				if py < 0 || py >= h {
					continue
				}
				for dx := 0; dx < width; dx++ {
					px := x + dx
					if flip {
						px = x + width - 1 - dx
					}
					if px < 0 || px >= w || row[dx] == '.' {
						continue
					}
					grid[py][px] = row[dx]
					if q != nil && px == q.x && py == q.y {
						hit = partHit{Source: clean, Name: name, X: dx, Y: dy, Symbol: string(row[dx]), Row: row}
					}
				}
			}
		}
		result := make([]starlark.Value, h)
		for y, row := range grid {
			result[y] = starlark.String(row)
		}
		list := starlark.NewList(result)
		list.Freeze()
		if hit.Name != "" || hit.Stage != "" {
			q.hits[list] = hit
		}
		return list, nil
	}
	mod := &starlarkstruct.Module{Name: "parts", Members: starlark.StringDict{"legend": legend, "parts": parts, "frame": starlark.NewBuiltin("frame", frame)}}
	mod.Freeze()
	st.books[clean] = mod
	return mod, nil
}

func partStrings(rows []string) *starlark.List {
	list := make([]starlark.Value, len(rows))
	for i, r := range rows {
		list[i] = starlark.String(r)
	}
	return starlark.NewList(list)
}
