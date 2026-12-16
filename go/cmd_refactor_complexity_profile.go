package main

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"strings"
)

type complexityTime struct {
	SelfMS      float64 `json:"selfMs"`
	InclusiveMS float64 `json:"inclusiveMs"`
}

// TeaVM のフレームとコンパイラが付けた番号を除き、Flix の宣言名に戻す。
func profileDefName(s string) string {
	if _, rest, ok := strings.Cut(s, "$flix_game_engine."); ok {
		s = rest
	}
	s = strings.TrimSuffix(s, "@caller")
	if mod, def, ok := strings.Cut(s, ".Def$"); ok {
		if i := strings.IndexAny(def, "$:"); i >= 0 {
			def = def[:i]
		}
		return mod + "." + def
	}
	return s
}

type complexitySamples struct {
	Nodes []struct {
		ID        int
		Children  []int
		CallFrame struct{ FunctionName string }
	}
	Samples    []int
	TimeDeltas []int
}

func loadComplexityProfile(profilePath, namesPath, reportPath string) (map[string]complexityTime, error) {
	return loadProfileOwners(profilePath, namesPath, reportPath, "", nil)
}

func loadProfileOwners(profilePath, namesPath, reportPath, filter string, defs map[string]costRow) (map[string]complexityTime, error) {
	var report struct {
		Raf            struct{ CPUFrames int }
		ProfiledBusyMS float64
	}
	var profile complexitySamples
	for _, input := range []struct {
		path string
		data any
	}{{reportPath, &report}, {profilePath, &profile}} {
		b, err := os.ReadFile(input.path)
		if err != nil {
			return nil, err
		}
		if err = json.Unmarshal(b, input.data); err != nil {
			return nil, fmt.Errorf("%s: %w", input.path, err)
		}
	}
	if report.Raf.CPUFrames <= 0 || report.ProfiledBusyMS <= 0 {
		return nil, fmt.Errorf("同じ --profile 計測の web-perf --out が必要です")
	}
	data, err := os.ReadFile(namesPath)
	if err != nil {
		return nil, err
	}
	if len(data) < 3 || data[0] != 1 {
		return nil, fmt.Errorf("classes.names のヘッダが不正です")
	}
	size, n := binary.Uvarint(data[1:])
	if n <= 0 || size > uint64(len(data)-1-n) {
		return nil, fmt.Errorf("classes.names の長さが不正です")
	}
	count, m := binary.Uvarint(data[1+n:])
	names := readWasmNames(namesPath)
	if m <= 0 || count == 0 || uint64(len(names)) != count {
		return nil, fmt.Errorf("classes.names の関数表が不正です")
	}
	return profile.ownerTimes(names, report.Raf.CPUFrames, report.ProfiledBusyMS, filter, defs)
}

func (p complexitySamples) times(names map[int]string, frames int, busyMS float64) (map[string]complexityTime, error) {
	return p.ownerTimes(names, frames, busyMS, "", nil)
}

func (p complexitySamples) ownerTimes(names map[int]string, frames int, busyMS float64, filter string, defs map[string]costRow) (map[string]complexityTime, error) {
	if len(p.Samples) < 2 || len(p.Samples) != len(p.TimeDeltas) {
		return nil, fmt.Errorf("CPU プロファイルの標本と時間差が不正です")
	}
	labels := map[int]string{}
	included := map[int]bool{}
	parent := map[int]int{}
	for _, node := range p.Nodes {
		if _, ok := labels[node.ID]; ok {
			return nil, fmt.Errorf("ノード %d が重複しています", node.ID)
		}
		raw := node.CallFrame.FunctionName
		name := wasmNameOf(names, raw)
		if strings.HasPrefix(raw, "wasm-function[") && name == raw {
			return nil, fmt.Errorf("%s を classes.names で解決できません", raw)
		}
		labels[node.ID] = profileDefName(name)
		included[node.ID] = strings.Contains(name, filter)
		for _, id := range node.Children {
			if _, ok := parent[id]; ok {
				return nil, fmt.Errorf("ノード %d の親が複数あります", id)
			}
			parent[id] = node.ID
		}
	}
	// web-perf と同じく標本から次の標本までを加算する。先に葉で集約し、同じスタックを何度も辿らない。
	weights := map[int]int64{}
	var total int64
	for i, id := range p.Samples {
		name, ok := labels[id]
		if !ok || p.TimeDeltas[i] < 0 {
			return nil, fmt.Errorf("標本 %d のノードまたは時間差が不正です", i)
		}
		if name == "(idle)" || name == "(program)" || i+1 == len(p.Samples) {
			continue
		}
		delta := int64(p.TimeDeltas[i+1])
		weights[id] += delta
		total += delta
	}
	if math.Abs(float64(total)/1000-busyMS) > 0.001 {
		return nil, fmt.Errorf("web-perf と CPU プロファイルの計測時間が一致しません")
	}
	type weight struct{ self, inclusive int64 }
	byName := map[string]weight{}
	for leaf, dt := range weights {
		if !included[leaf] {
			continue
		}
		seen := map[string]bool{}
		assigned := false
		id := leaf
		for depth := 0; ; depth++ {
			if depth >= len(labels) {
				return nil, fmt.Errorf("CPU プロファイルの呼び出し木に循環があります")
			}
			name := labels[id]
			// 再帰や @caller が重なる場合にも、1標本を同じ宣言へ二重に加算しない。
			if name != "" && !seen[name] {
				seen[name] = true
				v := byName[name]
				if filter == "" && id == leaf {
					v.self += dt
				}
				if _, ok := defs[name]; filter != "" && ok && !assigned {
					v.self += dt
					assigned = true
				}
				v.inclusive += dt
				byName[name] = v
			}
			next, ok := parent[id]
			if !ok {
				break
			}
			id = next
		}
		if filter != "" && !assigned {
			v := byName["(unattributed)"]
			v.self += dt
			v.inclusive += dt
			byName["(unattributed)"] = v
		}
	}
	result := map[string]complexityTime{}
	divisor := 1000 * float64(frames)
	for name, v := range byName {
		result[name] = complexityTime{float64(v.self) / divisor, float64(v.inclusive) / divisor}
	}
	return result, nil
}
