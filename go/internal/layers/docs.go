package layers

import (
	"fmt"
	"strings"
)

// DocsPath は manifest から生成する文書の置き場（根からの相対）。
const DocsPath = "docs/layers.md"

func cell(s string) string { return strings.ReplaceAll(strings.ReplaceAll(s, "|", "\\|"), "\n", " ") }

func kindWord(k string) string {
	switch k {
	case "pure":
		return "純粋"
	case "effect":
		return "effect"
	}
	return "混ざり"
}

func roleCell(m *Manifest, node string) string {
	if node == "" {
		return "（その役の `--top`）"
	}
	return "`" + node + "`"
}

// GenDocs は docs/layers.md の中身を manifest から作る（手で直さない）。
func GenDocs(m *Manifest) (string, error) {
	var b strings.Builder
	w := func(format string, a ...any) { fmt.Fprintf(&b, format, a...) }
	w("# 役（レイヤー）の一覧と「ここを開く」早見\n\n")
	w("このファイルは `bin/lint-rules/layers.json` から `bin/fge layers docs` が作る。手で直さない（`bin/fge layers check` が食い違いを止める）。\n")
	w("計画は plans/layer-split.md。役は「ファイルを置く区画の名前」で、抽象の境目（interface）は増やさない。\n\n")
	w("- 役でしぼって探す: `bin/fge refactor search <語> --layer <役>[:区画]`\n")
	w("- 新しいファイルを足した時: `bin/fge layers check` が当たる規則が無いと止める。`bin/fge layers add <ファイル>` で 1 行足す\n")
	w("- 役の向き（下の「依存してよい先」と逆の参照）は `bin/fge layers check` が止める。今ある物は凍結の件数で通し、増えた時だけ止める\n\n")

	w("## 役\n\n")
	w("| 役 | 役割 | 依存してよい先 | 純粋 / effect | package |\n|---|---|---|---|---|\n")
	for _, r := range m.Roles {
		deps := strings.Join(r.Deps, "・")
		if deps == "" {
			deps = "なし"
		}
		w("| **%s** | %s | %s | %s | %s |\n", r.Name, cell(r.Summary), deps, kindWord(r.Kind), strings.Join(r.Packages, "・"))
	}
	for _, r := range m.Roles {
		if len(r.Sections) == 0 {
			continue
		}
		w("\n`%s` の区画（`--layer %s:<区画>`）:\n\n| 区画 | 中身 | 区画の中で依存してよい先 |\n|---|---|---|\n", r.Name, r.Name)
		for _, s := range r.Sections {
			deps := strings.Join(s.Deps, "・")
			if deps == "" {
				deps = "なし"
			}
			w("| %s | %s | %s |\n", s.Name, cell(s.Summary), deps)
		}
	}

	table := func(title string, qs []Question) {
		w("\n## %s\n\n| 困りごと・やりたい事 | 開く役 | 補足 |\n|---|---|---|\n", title)
		for _, q := range qs {
			w("| %s | %s | %s |\n", cell(q.Ask), roleCell(m, q.Role), cell(q.Note))
		}
	}
	table("ここを開く（性能）", m.Questions.Perf)
	table("ここを開く（表現）", m.Questions.Look)
	w("\n1 つの変更が複数の役にまたがる時は、宣言（scene）→ 式（shading）→ 作家向けの口（drawing）の順に、1 つずつ別の問いとして 1 役に引く。\n")
	return b.String(), nil
}
