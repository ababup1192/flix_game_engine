//go:build windows

package flixlintentry

import "os"

// reraise は何もしない（Windows に送り直す signal は無く、終了コードのまま抜ける）。
func reraise(os.Signal) {}
