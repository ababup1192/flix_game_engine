# art-skill-gate 引き継ぎメモ
## 段 1 事実
- 記録 5 本を python3 -I で抜いた（ツール呼び出し・hook_blocking_error・サブエージェント）。表は art-skill-gate.md の「事実」。
- 仕組み: bin/lint-rules/hooks.json の artEdit（checks は sprite.json への Write|Edit の後だけ・remind は View.flix のみ・1 回）。
  agents-pack/settings.json の PostToolUse は Write|Edit が hook-art-edit、Grep|Bash が hook-search-nudge。Stop は hook-flix-work だけ。
  go は go/internal/hooks/{artedit,searchnudge,flixwork}.go・go/internal/rounds/rounds.go・go/internal/px/rounds.go。
  precommit.json に絵の批評の検査は無い。bench は commit しない。
## 段 2 打ち手
- 案 1〜4 と補足を art-skill-gate.md に。おすすめは 3→1→2。
## 段 3 測り
- 測りは art-skill-gate.md の「測り」の節が正。第 2 版でレビュー 1 の 3 点（rounds snap へ寄せる・SubagentStop 主・種類の書き方）を反映。

## 第 2 版
- v1 は scratchpad/art-skill-gate.v1.md。px critic-ask/done は廃止し rounds snap・rounds note に寄せた。S1 は知らせだけ。

## 第 3 版
- v2 は scratchpad/art-skill-gate.v2.md。単位を「生成スクリプト 1 本の束」に・知らせを周に合わせた文に（r2 以上は黙る・ベンチは r2 の案内を報告へ積む）・状態はゲームの根ごと＋hook 自身の log・最初の走りは取るだけ・S1 の合否の線・codex は Bash の組が無いので S1 対象外・印は 束×r1。

## 第 4 版
- v3 は scratchpad/art-skill-gate.v3.md。束の名前の取り方（heredoc・-c は変わった sprite.json から）・束は和に固定・--new・rounds snap 複数枚の作り替え（画像を作る関数に分割・幅をそろえ縦積み・上から順の名前・全部 sprite.json）・状態と log は build/art-nudge/ に session_id つき・hook-art-nudge と hooks.json の節・sync-agents の AddMissingHooks・parity・log と jsonl の突き合わせ。

## S1 実装（担当: worktree-agent-ae80a74dfb4b6e0c4）
### S1 rounds（完了）
- go/internal/rounds/rounds.go: WriteSpriteSheet を spriteSheetImage（1 枚の画像）＋ stackSheets（幅を最大にそろえ縦積み）＋ WriteSpriteSheets に分けた。1 枚の呼び方（WriteSpriteSheet）は同じ画素。段組み（4 枚ごと）は入れていない。
- snap は <名前> <絵…> <台本>。2 枚以上は全部 sprite.json（混在は終了 2）。出力に「N 段目: ファイル（コマ数）」。
- r1 に批評の依頼文・brief.md（debug/history/<名前>/brief.md・既にあれば上書きしない）・合言葉 word.txt（束の指紋の先頭 8 字）。PNG（px snap の道）にも出る・WAV には出さない。
- 新しい口 rounds note <名前> <返り> [rN]: rN.critic.md に積む。r1 は返りの 1 行目に合言葉が無ければ断る（終了 1）。
- 文言は bin/lint-rules/rounds.json の criticPrompt・briefLines（必須の欄）。テスト: go/internal/rounds/rounds_stack_test.go（6 本）。rounds・px のテストは緑。
### S2 hook-art-nudge（完了）
- go/internal/hooks/artnudge.go（RunArtNudge→artNudge）・cmd_hooks.go に登録・rules.go に ArtNudge 欄・hooks.json に artNudge 節。テストは artnudge_test.go（9 本・出荷した hooks.json で 1 本）。
- 計画と違えた所: afterCritic は throttle でなく「束ごとにセッションで 1 回」（r1 の知らせの 10 分以内に批評が終わると出なくなるため）。noCritic も 1 回で throttle の時計を進めない。first だけ 10 分に 1 回。
- 周の置き場は根の rounds.json の historyDir を直に読む（hooks から rounds を import しない）。
### S3 配線（完了）
- agents-pack/settings.json PostToolUse に Write|Edit|MultiEdit|Bash の hook-art-nudge。hooks.json artEdit.remind.message に批評の 1 行。codex-hooks.json・workspace/settings.json は触っていない。
### S4 確かめ・S5 commit（完了）
- 試しのゲーム scratchpad/artgame（game-starter）: 設定を消して make sync-agents で hook が足される事・hook-art-nudge の baseline→first（束 gen・2 枚）→間引き→rounds snap で 1 枚（上から順 2 段・r1 の依頼文と brief.md）→noCritic→rounds note まで通った。画素の差（既存 reference との）は出していない（1 枚の呼び方は同じ画像を返す）。
- commit 4e2439fef（worktree-agent-ae80a74dfb4b6e0c4・main へ merge していない）。
- 未了: 配り直し（既存ベンチの作業フォルダへ make sync-agents）・eval.md の 3 行・Codex への配線・workspace/settings.json への配線（足していない）・Stop/SubagentStop の止め（S2 の判定後）・1 枚が縦長になる時の段組み。
