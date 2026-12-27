package fontcatalog

import (
	"fmt"
	"os"
	"path/filepath"
)

// Preview は ids の見本が載る一覧の絵と、その中の位置を ids の順で返す。
// WhyNot: その場で描かない — 描き出しは default 以外の名前の書体を引けず、java の起動も要る。
func (c Catalog) Preview(engine string, ids []string) ([]string, error) {
	var lines []string
	for _, id := range ids {
		e, ok := c.Find(id)
		if !ok {
			return nil, fmt.Errorf("%s はカタログにない。次: bin/fge font search で id を調べる", id)
		}
		file, place := c.Sample(e.ID)
		path := filepath.Join(engine, file)
		if _, err := os.Stat(path); err != nil {
			return nil, fmt.Errorf("%s の見本を読めない: %w。次: engine の docs/gallery/fonts/ があるか確かめる", id, err)
		}
		lines = append(lines, fmt.Sprintf("%s: %s（%s）", e.ID, path, place))
	}
	return lines, nil
}
