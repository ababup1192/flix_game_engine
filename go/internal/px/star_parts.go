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
	Name   string `json:"part"`
	X      int    `json:"x"`
	Y      int    `json:"y"`
	Symbol string `json:"symbol"`
	Row    string `json:"row"`
}
type pickQuery struct {
	sprite, frame string
	x, y          int
	hits          map[*starlark.List]partHit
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
		return nil, fmt.Errorf("該当部品は%d件です。sprite・frame・座標と px.parts の使用箇所を確認してください", len(q.result))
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
			row, ok := starlark.AsString(base.Index(y))
			if !ok || len(row) != w {
				return nil, fmt.Errorf("base の行 %d の幅が一致しません", y)
			}
			for _, c := range row {
				if c != '.' && book.legend[string(c)] == "" {
					return nil, fmt.Errorf("base の色 %q がありません", c)
				}
			}
			grid[y] = []byte(row)
		}
		q := st.query
		var hit partHit
		if q != nil && base != nil {
			hit = q.hits[base]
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
						hit = partHit{clean, name, dx, dy, string(row[dx]), row}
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
		if hit.Name != "" {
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
