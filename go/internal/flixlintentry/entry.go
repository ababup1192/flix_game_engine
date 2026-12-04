// Package flixlintentry は `fge-go flixlint --home DIR [--java PATH] <flixlint の引数>` の口。
// flixlint の launcher（go/launch）を fge-go の中でそのまま流す（bash も sh も起こさない）。
package flixlintentry

import (
	"context"
	"fmt"
	"os"
	"os/signal"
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
