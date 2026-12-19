// Package flixlintentry は `fge-go flixlint --home DIR [--java PATH] <flixlint の引数>` の口。
// flixlint の launcher（go/launch）を fge-go の中でそのまま流す（bash も sh も起こさない）。
package flixlintentry

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"syscall"

	"github.com/ababup1192/flixlint/go/launch"
)

// Main は args（"flixlint" の後ろ）を流し、終了コードを返す。
// WhyNot: fge-go の registry を通さない — registry の handler は出力を貯めて終わってから書くので、lint の行も索引の --verbose も
// 終わるまで出ず、java の出力の順も崩れる。
func Main(args []string) int {
	home, java, rest, err := parseHead(args)
	if err != nil {
		fmt.Fprintf(os.Stderr, "fge-go flixlint: %v\n", err)
		return 4
	}
	if launch.Version == "0.10.0" && slices.Contains(rest, "--rules") && slices.Contains(rest, "--shim") && slices.Contains(rest, "--flix-jar") {
		var cleanup func()
		home, cleanup, err = lintSources(home)
		if err != nil {
			fmt.Fprintf(os.Stderr, "fge-go flixlint: %v\n", err)
			return 4
		}
		defer cleanup()
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	sigs := make(chan os.Signal, 1)
	signal.Notify(sigs, os.Interrupt, syscall.SIGTERM)
	var got os.Signal
	done := make(chan struct{})
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		select {
		case got = <-sigs:
			cancel()
		case <-done:
		}
	}()
	code := launch.Run(ctx, launch.Options{Home: home, Java: java, Stdout: os.Stdout, Stderr: os.Stderr}, rest)
	close(done)
	<-finished
	if got != nil {
		// 呼び手（make・heavy）からは、bash の時と同じく signal で落ちたように見せる。
		reraise(got)
	}
	return code
}

// parseHead は先頭に続く --home DIR（必須）と --java PATH だけを読んで外す。
// WhyNot: 後ろの flixlint の引数に同じ字が出ても食べない — flixlint 自身の旗と取り違えない。
func parseHead(args []string) (home, java string, rest []string, err error) {
	rest = args
	for len(rest) > 0 {
		var dst *string
		switch rest[0] {
		case "--home":
			dst = &home
		case "--java":
			dst = &java
		default:
			goto done
		}
		if len(rest) < 2 {
			return "", "", nil, fmt.Errorf("%s に値がありません", rest[0])
		}
		*dst = rest[1]
		rest = rest[2:]
	}
done:
	if home == "" {
		return "", "", nil, fmt.Errorf("--home DIR が要ります（flixlint の本体の置き場。呼ぶのは fge-go 自身だけです）")
	}
	return home, java, rest, nil
}

// flixlint 0.10.0 の Rel は region を effect として使う。旧版の engine と共有するキャッシュは書き換えない。
func lintSources(home string) (string, func(), error) {
	dir, err := os.MkdirTemp("", "fge-flixlint-*")
	if err != nil {
		return "", nil, err
	}
	cleanup := func() { os.RemoveAll(dir) }
	if err := os.CopyFS(filepath.Join(dir, "src"), os.DirFS(filepath.Join(home, "src"))); err != nil {
		cleanup()
		return "", nil, err
	}
	for _, name := range []string{"flix.toml", "src/Flixlint/Rel.flix"} {
		data, err := os.ReadFile(filepath.Join(home, name))
		if err == nil {
			if name != "flix.toml" {
				data = bytes.ReplaceAll(data, []byte(`\ r) \ r =`), []byte(`\ { Read[r], Write[r] }) \ Write[r] =`))
				data = bytes.ReplaceAll(data, []byte(`Unit \ r =`), []byte(`Unit \ { Read[r], Write[r] } =`))
			}
			err = os.WriteFile(filepath.Join(dir, name), data, 0644)
		}
		if err != nil {
			cleanup()
			return "", nil, err
		}
	}
	return dir, cleanup, nil
}
