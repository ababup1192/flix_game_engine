package fontcatalog

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

const (
	ThemePath   = "src/Theme.flix"
	ThemeMarker = "// fge font:"
)

var (
	smoothLine = regexp.MustCompile(`^UiTheme\.custom\("default", [0-9]+(\.[0-9]+)?, palette\) \|> UiTheme\.scaledTo\(([0-9]+(\.[0-9]+)?)\)$`)
	pixelLine  = regexp.MustCompile(`^UiTheme\.customPixel\("default", [0-9]+(\.[0-9]+)?, palette\)$`)
)

const bodySize = 23

func number(v float64) string {
	s := strconv.FormatFloat(v, 'f', -1, 64)
	if !strings.Contains(s, ".") {
		s += ".0"
	}
	return s
}

// ThemeLine は本文の書体に合う Theme.flix の 1 行（pixel は元の大きさ・0 ならなめらかな書体）。
func ThemeLine(pixel int, designHeight float64) string {
	if pixel > 0 {
		return fmt.Sprintf(`UiTheme.customPixel("default", %s, palette)`, number(float64(pixel)))
	}
	return fmt.Sprintf(`UiTheme.custom("default", %s, palette) |> UiTheme.scaledTo(%s)`, number(bodySize), number(designHeight))
}

// ScaledTo は Theme.flix の目印の下がなめらかな形の時、その scaledTo の数。
func ScaledTo(game string) (float64, bool) {
	b, err := os.ReadFile(filepath.Join(game, ThemePath))
	if err != nil {
		return 0, false
	}
	lines := strings.Split(string(b), "\n")
	for i := 0; i+1 < len(lines); i++ {
		if !strings.HasPrefix(strings.TrimSpace(lines[i]), ThemeMarker) {
			continue
		}
		if m := smoothLine.FindStringSubmatch(strings.TrimSpace(lines[i+1])); m != nil {
			v, err := strconv.ParseFloat(m[2], 64)
			return v, err == nil
		}
	}
	return 0, false
}

// rewriteTheme は書き替えた後の全文を返す。書き替えてよい形でなければ、何も書かずに入れる行を示して失敗する。
func rewriteTheme(game, line string) ([]byte, error) {
	refuse := func(why string) ([]byte, error) {
		return nil, fmt.Errorf("%s %s。何も書き換えていません。目印の行を 1 つにして、下の行を次にしてください:\n    %s 下の 1 行は fge font add が書き替える\n    %s",
			ThemePath, why, ThemeMarker, line)
	}
	b, err := os.ReadFile(filepath.Join(game, ThemePath))
	if err != nil {
		return refuse("がありません")
	}
	lines := strings.Split(string(b), "\n")
	var marks []int
	for i, l := range lines {
		if strings.HasPrefix(strings.TrimSpace(l), ThemeMarker) {
			marks = append(marks, i)
		}
	}
	if len(marks) != 1 || marks[0]+1 >= len(lines) {
		return refuse(fmt.Sprintf("の目印（%s）が %d 個です", ThemeMarker, len(marks)))
	}
	at := marks[0] + 1
	old := strings.TrimSpace(lines[at])
	if !smoothLine.MatchString(old) && !pixelLine.MatchString(old) {
		return refuse("の目印の下の行が手で直されています")
	}
	lines[at] = lines[at][:len(lines[at])-len(strings.TrimLeft(lines[at], " \t"))] + line
	return []byte(strings.Join(lines, "\n")), nil
}
