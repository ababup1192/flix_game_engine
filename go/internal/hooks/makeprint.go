package hooks

// `make -p` を止める（hook-search-first の中）。
//
// WhyNot: -p だけを見て止めない。-n・-q・`-f /dev/null` が付く形は走らせないので通す（一覧を安全に取れる形）。
// WhyNot: Makefile の ENGINE が $(…) を含む式なら場所の文に使わない。式をそのまま見せても engine の場所にならない。

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// MakePrint は make -p を止める設定（hooks.json の makePrint）。無い hooks.json では何もしない。
type MakePrint struct {
	// Message は理由の本文（{engine} は EngineNote を置いた文、ENGINE が読めなければ空）。
	Message string `json:"message"`
	// EngineNote は ENGINE の値が読めた時に Message へ足す文（{engine}・{file} が置き換わる）。
	EngineNote string `json:"engineNote"`
}

var engineLine = regexp.MustCompile(`^\s*ENGINE\s*(?:\?=|:=|=)\s*(.+?)\s*$`)

// makePrintReason は make -p を止める理由。止めない時は空。
func makePrintReason(p Payload, r *Rules) string {
	cfg := r.MakePrint
	if cfg == nil || p.str("tool_name") != "Bash" {
		return ""
	}
	cmd := p.sub("tool_input").str("command")
	dir := p.str("cwd")
	for _, seg := range shellSegments(runnableShell(cmd)) {
		w := shellWords(strings.TrimSpace(seg))
		for len(w) > 0 && strings.Contains(w[0], "=") && !strings.HasPrefix(w[0], "-") {
			w = w[1:]
		}
		if len(w) == 2 && w[0] == "cd" {
			dir = resolveDir(dir, w[1])
			continue
		}
		if len(w) == 0 || filepath.Base(w[0]) != "make" {
			continue
		}
		prints, runs, at := makeFlags(w[1:])
		if at != "" {
			dir = resolveDir(dir, at)
		}
		if !prints || !runs {
			continue
		}
		note := ""
		if v, file := engineOf(dir); v != "" {
			note = fill(cfg.EngineNote, map[string]string{"engine": v, "file": file})
		}
		return fill(cfg.Message, map[string]string{"engine": note})
	}
	return ""
}

// makeFlags は make の引数から、-p が付くか・ターゲットを走らせる形か・-C の先を読む。
func makeFlags(args []string) (prints, runs bool, at string) {
	runs = true
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--":
			return
		case a == "--print-data-base":
			prints = true
		case a == "--dry-run" || a == "--just-print" || a == "--recon" || a == "--question":
			runs = false
		case a == "--file=/dev/null" || a == "--makefile=/dev/null":
			runs = false
		case strings.HasPrefix(a, "--directory="):
			at = strings.TrimPrefix(a, "--directory=")
		case strings.HasPrefix(a, "-") && !strings.HasPrefix(a, "--"):
			for j := 1; j < len(a); j++ {
				c := a[j]
				if c == 'p' {
					prints = true
				} else if c == 'n' || c == 'q' {
					runs = false
				} else if strings.IndexByte("fCIjolWEO", c) >= 0 {
					rest := a[j+1:]
					if rest == "" && i+1 < len(args) {
						rest = args[i+1]
						i++
					}
					if c == 'f' && rest == "/dev/null" {
						runs = false
					}
					if c == 'C' {
						at = rest
					}
					break
				}
			}
		}
	}
	return
}

// engineOf は dir の local.mk（無ければ Makefile）の ENGINE の値と、読んだファイル名。
func engineOf(dir string) (value, file string) {
	for _, name := range []string{"local.mk", "Makefile"} {
		data, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			continue
		}
		for _, line := range strings.Split(string(data), "\n") {
			if m := engineLine.FindStringSubmatch(line); m != nil && !strings.Contains(m[1], "$(") {
				return m[1], name
			}
		}
	}
	return "", ""
}
