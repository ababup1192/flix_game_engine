package main

import (
	"fmt"
	"os"
	"path/filepath"

	"github.com/evanw/esbuild/pkg/api"
)

// エンジンと TeaVM の配信用 JS だけを縮小する。別々の script から使うグローバル名は保つ。
func writeWebScript(out, name string, source []byte) error {
	result := api.Transform(string(source), api.TransformOptions{
		Sourcefile:        name,
		MinifyWhitespace:  true,
		MinifyIdentifiers: true,
		MinifySyntax:      true,
		LegalComments:     api.LegalCommentsInline,
		Charset:           api.CharsetUTF8,
	})
	if len(result.Errors) > 0 {
		return fmt.Errorf("%s の縮小に失敗: %s", name, api.FormatMessages(result.Errors, api.FormatMessagesOptions{Kind: api.ErrorMessage})[0])
	}
	return os.WriteFile(filepath.Join(out, name), result.Code, 0o644)
}
