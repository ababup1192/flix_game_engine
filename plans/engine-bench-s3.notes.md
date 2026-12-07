# S3 調べの引き継ぎメモ

## 段 1: 調べる（済）
- 作業: scratchpad/s3/ の tl.py（時系列）・s3.py（境目後の分・応答・cache 読）・cls.py（自動分類）。内訳は手分類（plans/engine-bench-s3.md の表）。
- 境目: flix は最初の `flow run` の tool_result（「フレーム（」を含む）。Godot・Unity は最初の自動テストを走らせた応答（godot-rpg 18・godot-pf 15・unity-rpg 25・unity-pf 19）。
- S3 は RPG 49 応答・6.8 分・11.0M、PF 39・8.9・12.7M。Godot 25/20・Unity 16/13。
- 門: 応答の 35〜41%。.flix の書き込みは Edit 0・Bash 置換が 8 割。
- 出力の大きさ: S3 の tool_result は RPG 35k 字・PF 22k 字で小さい（担当が自分で絞る）。絞りが往復を生む。
- .flix に grep は使っていない（go・json・md のみ）。refactor も回していない（読むだけの担当）。
- precommit の実装: go/cmd_precommit.go・go/internal/precommit・bin/lint-rules/precommit.json。hook-art-edit: go/internal/hooks/artedit.go・cmd_hooks.go。
## 段 2・3: 打ち手と測り方を plans/engine-bench-s3.md に書いた（済）。
## 未確認
- jargon・doc-refs が未ステージの差分でも動くか。
- スパイク B の commit の約 1 万字の全文は記録が無く、依頼文の数字のまま。

## 第 2 版（review1 74 点への直し）
- 推し順を P1 → D → P2、P2 は書きかけで立たない規則に絞る、見込みの二重数え直し（RPG 23→約 10・PF 24→約 10）、起点（全 flow 緑の写し）・本数 A2・B2、合否の線、P3 を E へ・rm -i は端末側へ。旧版は scratchpad/s3/engine-bench-s3.v1.md。

## 第 3 版（review2 79 点への直し）
- 旧版は scratchpad/s3/engine-bench-s3.v2.md。直し: 規則の 3 分け（2.2・実物の規則名で）・作業ツリーのモード（未追跡も・差分を読む 6 本・doc-refs は差分を読まない）・P1 を中に・不変は新旧 precommit を同じ入力で比べる形・合否から「集合が同じか多い」を外す。
- **D（plans/check-fix-hints.md）へ渡す件**: 結果の形は既にある checkres（docs/check-results.md・code/level/status/where/fix.hint/msg）にそろえ、D の Report も checkres の 1 件の並びで持つ。P1 の「止めた規則の表」も同じ形（持ち主は D）。pub-no-caller の直し方は remove-dead（呼び手が中にも無い）と make-private（中にある）に分ける。未使用 def の処方箋は D の担当範囲（P2 には置かない）。
- 未確認: check の型検査の結果を flixlint へ使い回せるか・flixlint の出力の形（別リポ）。

## 第 4 版（review3 84 点の残り）
- 旧版は scratchpad/s3/engine-bench-s3.v3.md。直し: checkres の位置（file・line が無い）と D は --json の口だけそろえる線・P1 を P1a（checkres 無し）と P1b に分割・referenceDrift・docsSync・runLocal を表へ・flixlint は game-starter の lint/rules.flix の文のデータ直し（P4）・古い bin/fge は検査 1 本ずつ流して集合を取る・P2 は commit の道も書き換えると明記・見出しの「担当範囲」を言い換え。
- D へ（前の版の「D の Report も checkres の並び」は取り下げ）: Report は D の中の形のまま。外へ出す --json の口だけ checkres の並びにそろえる。
