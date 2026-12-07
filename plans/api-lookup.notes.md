# api-lookup 引き継ぎメモ

## 段 1 調べる（済）
- 原因 A: `doclookup.API` が字を含む行を拾う grep。節の宣言行に Mod 名が無い。
- 原因 B: `Module`・guide の行はファイルの場所が先頭。api への案内なし。
- 原因 C: hook は名前の grep・丸読みだけ。search-first の matcher は `Grep|Bash`（Read 無し）。
- 別件の不具合: `names.go` の `digestEntries` が説明の頭が backtick の宣言を落とす（`guide TextDraw` が pub 4 個、`wrappedSize` が引けない）。案 1 の前に直す。
- guide には Mod 一覧（`route.go` の `writeModList`）が既にある。api の Mod 対応はそれと同じ物差しで作る。
- engine の根は `docs/api-digest/` を持つフォルダ。ファイル → Mod は api-digest の `## Mod — \`file\`` の行で引ける。

## 段 2 計画を書く（済）
- `plans/api-lookup.md`（案 1 api の Mod 節・案 2 自動の hint・案 3 hook）。deny（Mod ごとに最初の 1 回・答えを理由に入れる）に決めた。

## 段 3 穴探し（済）
- 直した穴は計画の中に反映済み（二重の deny・`$ENGINE` 変数・engine を直す人の除外・hint が clip で切れる）。
- 決めきれなかった点は計画の 7。

## 調べた回数
- refactor で引いた回数 0・.flix への grep 0（.flix は 1 本も読んでいない。読んだのは go のソースと md・json だけ）。

## レビュー 1（74 点・plans/api-lookup.review1.md）
- 事実: digestEntries の取り違えは正しい（TextDraw は 8 宣言中 4 つが落ちる）。原因 C の「sed -n は何もせず通る」は一部違う（lineReadReason が最初の 1 回は止める）。manifest.json は無い。engine の .claude/settings.json にも search-first がある。
- 重い: engine の人の除外を cwd で決めると、cd $ENGINE 後のゲームの担当が全部通る → root（CLAUDE_PROJECT_DIR）が docs/api-digest を持つかで決める。
- 重い: api-first → lineRead → search-first で 1 つの読みが最大 3 回止まる。read guard（exit 2・いつも止める）とも今決める。理由は字数でも切る。
- 案 2 は行ごとの hint より出力の末尾 1 行にまとめる方を勧めた。permissionDecision: allow は許可の確認を飛ばすので使わない。

## 第 2 版（レビュー 1 の 74 点を反映）
- engine を直す人は `CLAUDE_PROJECT_DIR` 自身が `docs/api-digest/` を持つかで決める（cwd は使わない。`c.root` は payload のパスから根を探すので使わず、環境変数を `RunSearchFirst` へ渡す）。
- 止める道を 1 か所に: `engineOwner` が持ち主を api-first にし、lineRead・名前の grep・read guard は engine の節ありファイルでは何も言わない（read guard の refactor 案内の食い違いもここで消える）。
- 理由は 3,000 字・歯止めは異なる Mod 6 個（本文・規約・テストでそろえた）。ファイル → Mod は見出しのパスと完全一致。`API` は節の一致を `qualifiedRe` より先に見る。
- 案 2 は出力の末尾に Mod をまとめた 1 行。`allow` は使わず、`additionalContext` の確認を段 0 に。原因 C の sed の記述・manifest・engine 自身の settings も直した。check-watch との重なりの節を足した（順番は api-lookup が先）。

## レビュー 2（80 点・plans/api-lookup.review2.md）
- レビュー 1 の指摘はほぼ全部入った。
- 必ず直す: hooks → doclookup の import は循環する（doclookup → stageengine → hooks。`go list -deps` で確認）。digest の読み手を新しい葉のパッケージ（例 `internal/apidigest`）へ移して両方から使う。
- 直す: 歯止め超え・記録が読めない時も持ち主が api-first のままだと、read guard・lineRead・search-first が全部黙り、大きい engine の cat が一度も止まらない → その時は今まで通りの止めへ返す。
- 書き漏れ: `cmdHookReadGuard` にも CLAUDE_PROJECT_DIR を渡す（cmd_hooks.go の変更は 2 か所）。段 0 は確かめられても deny で実装する、と一言。

## 第 3 版（レビュー 2 の 80 点を反映）
- import の循環（doclookup → stageengine → hooks）を解くため、digest の読み手を標準ライブラリだけの新パッケージ `go/internal/apidigest` へ移した（doclookup と hooks が使う）。
- 持ち主は「api-first がこの呼びで止める・印のある Mod」だけ。歯止め超え・記録が読めない時は今までの止めへ返す。印の後も Bash の全部読みは read guard が止める。名前の grep で呼び手が消えるのは許す（1 行）。
- `cmdHookReadGuard` にも `CLAUDE_PROJECT_DIR` を渡す（cmd_hooks.go は 2 か所）。check-watch.md の重なりの表の 1 行だけ直した。
- 段 0 は、確かめられても deny で実装（弱めるのは測り 3 の後）。engine 自身の settings に Read は足さない。

## レビュー 3（88 点・plans/api-lookup.review3.md）
- レビュー 2 の 5 点（循環・何もせず通る・read guard の projectDir・段 0・engine の settings）はどれも直った。
- 実装前にそろえる書き残し: ①`RunReadGuard` の箇条は cat も `continue` するように読めるが、表は「印の後も Bash の全部読みは止める」。止める回は全部 continue・印の後は Read だけ continue、と書き分ける ②印の後の sed は 150 行以下だけ通る、とテストに書く ③`doclookup/names.go`・`doclookup.FileMods` の残りを `apidigest` の名前にそろえる。

## 実装 段 0（済）
- PreToolUse の additionalContext: 実装を始める前の確認は省略せず別途記載（下の段 0 追記を参照）。deny で実装する（計画どおり）。
- 名前の衝突: `go/internal/apidigest` は既に digest の書き出し側（`apidigest.Run`）が使っている。読み手の新パッケージは `go/internal/digestreader` にした（計画の名前から外れた所はここだけ・形は同じ）。
- 既存の失敗: main の HEAD で `TestRecallDev`・`TestRecallTune272` が床割れ（dev 60.3/82.1・tune272 46.4/65.7）。今回の変更の前から（main の go でも同じ数字）。

## 実装 段 1（案 1）: 済
- digestreader（Entries・Sections・FileMods・Find・Children・Render・NameOf）と、doclookup の API（節・大小違い・畳み・--all・子の行・近い Mod）。cmd_doclookup の `--all`。
- 段 0 確認: Claude Code の hooks 文書で PreToolUse の `hookSpecificOutput.additionalContext` は使える（system reminder で次のリクエストに載る。deny との併用は未確認）。計画どおり deny で実装。
- 訂正: digestreader は親の指示で既存の `go/internal/apidigest`（reader.go・reader_test.go）へ統合済み。`go list -deps ./internal/apidigest` に hooks は無い。

## 実装 段 2（案 2）: 済
- DigestMods・apiFooter（doclookup.go）、Module と guide の writeHits の末尾 1 行、Mod 一覧の api 行、docsearch.json の messages.apiFooter、`refactor show/usages` の外れで engine の Mod なら `engine の名前は bin/fge api …`（cmd_refactor.go の addEngineAPIHint。ゲームの根は trees 経路を通らないので rootStatus でなく cmdRefactorRun の後ろに置いた）。

## 実装 段 3（案 3）・配り: 済
- `go/internal/hooks/apifirst.go`（engineOwner・ApiFirst・transcriptMarks）、RunSearchFirst/RunReadGuard に projectDir、cmd_hooks.go 2 か所、hooks.json の apiFirst、agents-pack 2 つの settings の matcher に Read。テストは apifirst_test.go。
- 手で確認: 偽ゲーム（flix.toml のみ）で sed → deny（api の節）・印の後は通る・CLAUDE_PROJECT_DIR が engine だと api-first は出ず従来の lineRead が出る。
