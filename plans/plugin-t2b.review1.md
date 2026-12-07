# plugin-t2b 第 1 レビュー（opus・12-07）: 76 点

範囲の切り出し・全部先に調べてから書く・バイト一致で冪等・engine（.flix）拡張 0 は良い。.flix の変更は本当に 0（go・plugin.json・stage-engine.json・文書だけ）。

## 直さないと実装に入れない所
1. **engine 束に plugins/ は入っていない（確認済み）**。`bin/lint-rules/stage-engine.json` の items に plugins が無い。「最初の 5 分で確認」ではなく、計画に「stage-engine.json へ `{"src":"plugins","dest":"plugins"}` を足す」を書く（bundle-zip・Studio の make stage-engine・ci/package-windows.ps1 が同じ一覧を通る）。足さないと配ったゲームで `plugin list` が空・`add` が「ありません」。今の samples は 0.127.0 固定で plugin コマンド自体が無いので、古い版の engine の時の文言（「この engine（版）には plugins/ がありません」）も決める。
2. **案内の食い違いが残る**: `go/internal/doclookup/pluginhint.go` の copy の 1 行「plugins/<名>/ を手で写す」と `pluginhint_test.go`、`go/cmd_plugin.go` の register 説明と usage（「engine 種類だけ」）が変更一覧に無い。guide の末尾行を `bin/fge plugin add <名>` に直す所を §5・§7 に足す。
3. **requires の連鎖を 1 本の walk に**: 今の `AddEngine` の walk は種類を見ずに名前を project.json へ足す。engine 種類の子が copy の親を持つ・copy の子が engine の親を持つ（novel→talk）の両方を、1 つの Add が種類ごとに「写す／宣言だけ」で振り分ける形にする。先に調べる範囲に**連鎖の全ファイル**と **project.json が読めるか（withPlugins が通るか）**を入れる（project.json が壊れていて写した後に止まると半分の状態が残る）。
4. **Windows の改行**: バイト一致の判定は autocrlf・エディタで CRLF になった写しを「元と違う」で止める。比べる時は CRLF→LF に揃え、書くのは元のまま（LF）。出力のパスは `filepath.ToSlash`。テストに CRLF の 1 本を足す。
5. **二重 mod の走査の決め**: ① 写し先そのもの（一致で「済み」のファイル）を除く（除かないと 2 回目に自分に当たって止まる）② Mod 名は plugin 名の変換（grid-move→GridMove）ではなく元ファイルの `mod` 行から取る ③ test/ の `mod TestPlugin<Mod>` も同じに見る。
6. **フォルダの形**: `src/Plugin/*.flix` の平らな物だけを前提にしている。novel（将来の copy）は `src/Plugin/Novel/…` の入れ子になりうる。「src/・test/ の下を入れ子ごと写す」か「plugin check が平らでない・.flix 以外のファイルを止める」のどちらかを決めて書く。

## あると良い所
- `src/Plugin.flix` が在って engine の物と違う時は触らず 1 行だけ知らせる（今は 4 本ともバイト一致・`pub mod Plugin {}`）。
- ゲームの根の判定は engine の `templates/game-starter` でも通る。engine の templates の下では止めるか確かめを出す（テンプレへ写すと全ゲームへ配られる）。
- 段 4 は plugin コマンドが未リリースなので、ゲームの local.mk の ENGINE か use-engine で作業中の engine を指す、と書く。
- 足すテスト: engine→copy の requires・project.json が壊れている時に 1 つも書かない・Plugin.flix が違う時・pluginhint の新しい文言・`--force` の後に project.json が 1 回だけ足される。
- engine の plugins/*.flix は engine の門で型検査されていない。「写したテストは単体で緑」は段 4 の 1 回が唯一の裏付けなので、段 4 を 4 本ぜんぶ・別々のゲームでも 1 回ずつに。
- もっと小さく: 二重 mod の走査は `bin/fge check` の Flix のエラーで出るので省いて出力の「次: 1」に任せる案（約 0.5 h 減）。`usage` 欄は残して良い（Decl に 1 欄・DisallowUnknownFields なので 4 本と同時に入れる順を守る）。
- 問い 5 は (b) 推し寄り: AGENTS.core.md の行は「手で写す」が誤りになるので直すべきだが、pluginhint と list の出力で案内できれば Studio の一致検査を待たずに出せる。
