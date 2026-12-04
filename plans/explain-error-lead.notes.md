# explain-error-lead 引き継ぎ
- 段1: prescribeReserved は "before 'x'" だけ拾い、"'spawn' is a keyword" を拾えなかった。
- 段2: 3 テスト追加（E6405→E6629 Hint・予約語優先・当たり無しは 1 件目）。
- 段3: leadIndex（予約語→他の処方箋→1 件目）。予約語の型は explain-error.json の reservedPatterns へ移した。go test ./... 緑。
