package px

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

type partBook struct {
	legend map[string]string
	parts  map[string][]string
	spans  map[string][][2]int64
	data   []byte
}

var partName = regexp.MustCompile(`^[a-zA-Z0-9_-]+(\.[a-zA-Z0-9_-]+)*$`)

// JSON の再整形で無関係な行まで差分に含めないよう、文字列の位置を記録する。
func parseBook(data []byte) (*partBook, error) {
	if !utf8.Valid(data) {
		return nil, errors.New("UTF-8 が必要です")
	}
	d := json.NewDecoder(bytes.NewReader(data))
	b := &partBook{map[string]string{}, map[string][]string{}, map[string][][2]int64{}, data}
	object := func(val func(string) error) error {
		if t, e := d.Token(); e != nil || t != json.Delim('{') {
			return fmt.Errorf("位置 %d にオブジェクトが必要です", d.InputOffset())
		}
		seen := map[string]bool{}
		for d.More() {
			t, e := d.Token()
			if e != nil {
				return e
			}
			key, ok := t.(string)
			if !ok || seen[key] {
				return fmt.Errorf("キー %q が不正か重複しています", key)
			}
			seen[key] = true
			if e = val(key); e != nil {
				return fmt.Errorf("%s: %w", key, e)
			}
		}
		_, e := d.Token()
		return e
	}
	err := object(func(field string) error {
		switch field {
		case "legend":
			return object(func(symbol string) error {
				var c string
				if len(symbol) != 1 || symbol == "." || !unicode.IsGraphic(rune(symbol[0])) || symbol == " " || d.Decode(&c) != nil || c == "" {
					return errors.New("色は . を除く表示可能な ASCII 1 字と色値で指定してください")
				}
				b.legend[symbol] = c
				return nil
			})
		case "parts":
			return object(func(name string) error {
				if !partName.MatchString(name) {
					return errors.New("部品名は英数字、_、-、区切りの . が使えます")
				}
				if t, e := d.Token(); e != nil || t != json.Delim('[') {
					return errors.New("行の配列が必要です")
				}
				for d.More() {
					start := d.InputOffset()
					var row string
					if e := d.Decode(&row); e != nil {
						return e
					}
					end := d.InputOffset()
					offset := bytes.IndexByte(data[start:end], '"')
					if offset < 0 || len(row) == 0 || len(row) > 1024 || len(b.parts[name]) >= 1024 {
						return errors.New("部品は縦横1〜1024pxです")
					}
					if rows := b.parts[name]; len(rows) > 0 && len(row) != len(rows[0]) {
						return fmt.Errorf("y=%d で幅が %d から %d に変わっています", len(rows), len(rows[0]), len(row))
					}
					b.parts[name] = append(b.parts[name], row)
					b.spans[name] = append(b.spans[name], [2]int64{start + int64(offset), end})
				}
				if len(b.parts[name]) == 0 {
					return errors.New("空の部品です")
				}
				_, e := d.Token()
				return e
			})
		default:
			return errors.New("legend と parts のみ指定できます")
		}
	})
	if err != nil {
		return nil, err
	}
	if _, e := d.Token(); e != io.EOF || len(b.parts) == 0 || len(b.legend) == 0 {
		return nil, errors.New("legend と parts を持つ JSON が1つ必要です")
	}
	for k, rows := range b.parts {
		for y, row := range rows {
			for x, c := range row {
				if c != '.' && b.legend[string(c)] == "" {
					return nil, fmt.Errorf("%s (%d,%d) 色 %q は legend にありません", k, x, y, c)
				}
			}
		}
	}
	return b, nil
}

func loadBook(root *os.Root, path string) (*partBook, error) {
	if !filepath.IsLocal(path) || !strings.HasSuffix(path, ".parts.json") {
		return nil, errors.New("作業フォルダ内の *.parts.json を指定してください")
	}
	f, e := root.Open(path)
	if e != nil {
		return nil, e
	}
	defer f.Close()
	info, e := f.Stat()
	if e != nil {
		return nil, e
	}
	if !info.Mode().IsRegular() || info.Size() > 8<<20 {
		return nil, errors.New("部品ファイルは8MiB以下の通常ファイルにしてください")
	}
	data, e := io.ReadAll(io.LimitReader(f, 8<<20+1))
	if e != nil {
		return nil, e
	}
	return parseBook(data)
}

type rowChange struct {
	Y      int    `json:"y"`
	Before string `json:"before"`
	After  string `json:"after"`
}

func runParts(root string, args []string) (any, error) {
	verb := args[0]
	arity := map[string]int{"tree": 2, "inspect": 3, "edit": 6, "undo": 3}
	if len(args) != arity[verb] {
		return nil, errors.New(cmdHelps[verb])
	}
	fs, e := os.OpenRoot(root)
	if e != nil {
		return nil, e
	}
	defer fs.Close()
	path := filepath.Clean(args[1])
	write := verb == "edit" || verb == "undo"
	if write {
		if !filepath.IsLocal(path) || !strings.HasSuffix(path, ".parts.json") {
			return nil, errors.New("作業フォルダ内の *.parts.json を指定してください")
		}
		fi, err := fs.Lstat(path)
		if err != nil {
			return nil, err
		}
		if !fi.Mode().IsRegular() {
			return nil, errors.New("編集対象は通常ファイルにしてください")
		}
		lock := path + ".lock"
		file, err := fs.OpenFile(lock, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
		if err != nil {
			return nil, err
		}
		file.Close()
		defer fs.Remove(lock)
	}
	b, e := loadBook(fs, path)
	if e != nil {
		return nil, e
	}
	if verb == "tree" {
		sizes := map[string][2]int{}
		for k, rows := range b.parts {
			sizes[k] = [2]int{len(rows[0]), len(rows)}
		}
		return sizes, nil
	}
	name := args[2]
	rows, ok := b.parts[name]
	if !ok {
		return nil, fmt.Errorf("部品 %q がありません", name)
	}
	if verb == "inspect" {
		legend := map[string]string{}
		for _, r := range rows {
			for _, c := range r {
				if c != '.' {
					legend[string(c)] = b.legend[string(c)]
				}
			}
		}
		return map[string]any{"part": name, "rows": rows, "legend": legend}, nil
	}
	history := fmt.Sprintf("debug/px/undo/%x.json", sha256.Sum256([]byte(path+"\x00"+name)))
	var c rowChange
	if verb == "undo" {
		raw, err := fs.ReadFile(history)
		if err != nil {
			return nil, err
		}
		if err = json.Unmarshal(raw, &c); err != nil {
			return nil, err
		}
		c.Before, c.After = c.After, c.Before
	} else {
		if c.Y, e = strconv.Atoi(args[3]); e != nil {
			return nil, errors.New("行番号は0から始まる整数です")
		}
		c.Before, c.After = args[4], args[5]
	}
	if c.Y < 0 || c.Y >= len(rows) || rows[c.Y] != c.Before {
		return nil, errors.New("対象行が一致しません。inspect で現在の行を確認してください")
	}
	if len(c.Before) != len(c.After) || c.Before == c.After {
		return nil, errors.New("幅を変えずに行を変更してください")
	}
	span := b.spans[name][c.Y]
	quoted, _ := json.Marshal(c.After)
	data := slices.Concat(b.data[:span[0]], quoted, b.data[span[1]:])
	if _, err := parseBook(data); err != nil {
		return nil, err
	}
	info, e := fs.Stat(path)
	if e != nil {
		return nil, e
	}
	var previous []byte
	if verb == "edit" {
		previous, e = fs.ReadFile(history)
		if e != nil && !errors.Is(e, os.ErrNotExist) {
			return nil, e
		}
		if err := fs.MkdirAll(filepath.Dir(history), 0755); err != nil {
			return nil, err
		}
		encoded, _ := json.Marshal(c)
		if err := savePartFile(fs, history, encoded, 0600); err != nil {
			return nil, err
		}
	}
	if e = savePartFile(fs, path, data, info.Mode().Perm()); e != nil {
		if verb == "edit" {
			if previous == nil {
				return nil, errors.Join(e, fs.Remove(history))
			}
			return nil, errors.Join(e, savePartFile(fs, history, previous, 0600))
		}
		return nil, e
	}
	if verb == "undo" {
		if e = fs.Remove(history); e != nil {
			return nil, e
		}
	}
	return c, nil
}

func savePartFile(fs *os.Root, path string, data []byte, mode os.FileMode) error {
	tmp := path + ".tmp"
	f, e := fs.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_EXCL, mode)
	if e != nil {
		return e
	}
	defer fs.Remove(tmp)
	_, e = f.Write(data)
	closeErr := f.Close()
	if e != nil {
		return e
	}
	if closeErr != nil {
		return closeErr
	}
	return fs.Rename(tmp, path)
}
