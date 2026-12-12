
## Go
(読むだけ担当の所見。対象: go/cmd_live.go 857 行・go/cmd_live_novel.go 639 行・go/internal/docshape)
- 高: /api/doc・/api/flows・/api/ai-memos の POST に Origin/Host 検査・サイズ上限・排他が無い（cmd_live.go:715-786, 555-596）。他サイトからの text/plain POST で書ける。
- 中: novel 専用が汎用サーバに混在（cmd_live.go:241 の kind 分岐・:644 countYarnInboxMemos・:630 normalizeAiMemos・:317 detectLiveProject の assets/talk）。ルート表をモジュール化したい。
- 中: /api/play の dirtyEditors が実質 "*" 1 本で、最初の play が消費すると他タブは reload されない（cmd_live_novel.go:88-94,125-128）。
- 中: exec に timeout 無し・PUT /api/yarn と GET /api/graph が毎回プロセス起動（cmd_live_novel.go:401-424）。
- 中: エディタ取得が部分展開でも index.html があれば有効扱い・checksum 無し・latest 固定（cmd_live.go:388-438, 349）。
- 低: テストが薄い（traversal・registry・tar・PUT /api/yarn・dirty reload が無し）。
- docshape の live 契約は events/objects のみ。editor.live.kind の値検査なし（internal/docshape/docshape.go:332-377）。

## UI
（担当: UI。読むだけ。flix-game-live-editor 94517de..aac93e9 / flix-novel-editor f887029,e584625）
- 高: live-editor main.ts:1923-1936 140ms ポーリングが in-flight ガード無し + 毎回 renderTimeline の innerHTML 全再構築（:1048-1081）
- 高: schema-form.ts は kind=list/record/catalog・type=bool/color/grid/string/number を扱えず、bool は text 入力で文字列 "true" を書く（main.ts:788-804）
- 中: float の step が Math.max(0.5,…) で 0.1〜3 のような小レンジが 0.5 刻み（main.ts:790）
- 中: 全量 POST /api/doc がデバウンス後に外部編集（AI）を上書き（main.ts:413-419）
- 中: novel local-fast-bridge.ts:147 `POST /vars?${name}=` の name が未エンコード、message に ev.source/origin 検査なし（:13, :35）
- 中: エンジン cmd_live.go:345-381 は latest を無署名・無バージョンで取得しキャッシュを更新しない
- 低: novel /api/config を main.ts:15 と Main.elm:198 で二重取得、top-level await で起動が待つ
詳細は最終報告を参照。
