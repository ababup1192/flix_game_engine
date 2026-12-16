package main

import (
	"fmt"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flixlint/go/refactor"
)

// 名前の索引だけ残っていても、違う走行の AST で計算量を報告しない。
func complexityASTDir(root string, rebuild func() error) (string, error) {
	dir := filepath.Join(root, "build", "refactor")
	gen := filepath.Join(dir, "generic-resolved")
	key := filepath.Join(dir, "spans-resolved.key")
	if !genericMatchesIndex(gen, key) {
		if err := rebuild(); err != nil {
			return "", err
		}
		if !genericMatchesIndex(gen, key) {
			return "", fmt.Errorf("作り直した AST（%s）が resolved の索引と一致しません", gen)
		}
	}
	return gen, nil
}

func loadComplexityAST(root string) (*refactor.Ast, error) {
	if err := refreshSpansIndex(root); err != nil {
		return nil, err
	}
	gen, err := complexityASTDir(root, func() error {
		var out, diag strings.Builder
		if code := cmdRefactorRun(&out, &diag, root, []string{"index", "--stage", "resolved", "--rebuild"}); code != 0 {
			return fmt.Errorf("resolved の索引を作り直せません（終了コード %d）%s", code, strings.TrimSpace(diag.String()))
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	cfg, err := refactor.LoadConfig(root)
	if err != nil {
		return nil, err
	}
	fl, err := findFlixlint(root, cfg)
	if err != nil {
		return nil, err
	}
	ast, err := refactor.LoadAst(gen, fl.Home)
	if err != nil {
		return nil, fmt.Errorf("%w。bin/fge refactor index --stage resolved --rebuild で再生成してください", err)
	}
	if ast.Stage != "resolved" {
		return nil, fmt.Errorf("AST の段が resolved と異なります（%s）", ast.Stage)
	}
	return ast, nil
}
