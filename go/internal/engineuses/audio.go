package engineuses

// AudioTimingLine は前後の状態で同じ時刻をまたぐ比較を見つけた行を返す。
// WhyNot: HP や得点のしきい値、単なる待ち時間まで Timeline に誘導しない。
func AudioTimingLine(src string) int {
	tokens := tokenize(src)
	line := 0
	for i, t := range tokens {
		if t.text == "Timeline" || t.text == "soundsOnClock" || t.text == "soundsBetweenTimes" {
			return 0
		}
		if line != 0 || t.kind != tokIdent {
			continue
		}
		left, n, ok := timeComparison(tokens[i:])
		if !ok || i+n >= len(tokens) || tokens[i+n].text != "and" {
			continue
		}
		right, m, ok := timeComparison(tokens[i+n+1:])
		if !ok || left.owner == right.owner || left.field != right.field || left.op == right.op || left.limit != right.limit {
			continue
		}
		if end := i + n + 1 + m; end < len(tokens) {
			switch tokens[end].text {
			case "+", "-", "*", "/", "#", ".", "(":
				continue
			}
		}
		line = t.line + 1
	}
	return line
}

type comparison struct{ owner, field, op, limit string }

func timeComparison(ts []token) (comparison, int, bool) {
	var c comparison
	if len(ts) < 5 || ts[0].kind != tokIdent || ts[1].text != "#" || (ts[3].text != "<" && ts[3].text != ">") {
		return c, 0, false
	}
	switch ts[2].text {
	case "age", "elapsed", "time", "timer", "t", "now", "clock":
	default:
		return c, 0, false
	}
	c.owner, c.field, c.op = ts[0].text, ts[2].text, ts[3].text
	i := 4
	if ts[i].text == "=" {
		i++
	}
	if i < len(ts) && ts[i].text >= "0" && ts[i].text <= "9" {
		j := i
		for j < len(ts) && (ts[j].text == "." || (ts[j].text >= "0" && ts[j].text <= "9")) {
			c.limit += ts[j].text
			j++
		}
		return c, j, true
	}
	if i >= len(ts) || ts[i].kind != tokIdent {
		return c, 0, false
	}
	if i+2 < len(ts) && ts[i+1].text == "#" && ts[i+2].kind == tokIdent {
		c.limit = "#" + ts[i+2].text
		return c, i + 3, true
	}
	c.limit = ts[i].text
	return c, i + 1, true
}
