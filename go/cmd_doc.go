package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/docscaffold"
)

const docUsage = "使い方: bin/fge doc new <名前> <欄>…（詳しくは bin/fge doc new）"

func init() {
	// WhyNot: engineOnly にしないのは、Doc を足すのが配った先のゲームだから。
	register("doc", "ゲームの値の Doc（src/doc/<Name>Doc.flix と Res への 3 行）を 1 回だけ書く（doc new <名前> key:型=default[min,max]@label …）", cmdDoc)
}

func cmdDoc(out, errOut *strings.Builder, rest []string, _ bool) int {
	rest = dropJSONFlag(rest)
	if len(rest) == 0 || rest[0] != "new" {
		fmt.Fprintln(errOut, docUsage+"\n"+docscaffold.Usage)
		return 2
	}
	root, err := os.Getwd()
	if err != nil {
		fmt.Fprintf(errOut, "doc: %v\n", err)
		return 1
	}
	return docscaffold.Run(out, errOut, root, rest[1:])
}
