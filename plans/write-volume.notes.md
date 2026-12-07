# write-volume 引き継ぎメモ（読むだけ・測るだけの調べ）

スクリプト: /private/tmp/claude-501/s/836985953111/scratchpad/writevol/（ev.py = 取る・an.py = 分ける・comp.py = 字の中身・tok.py = トークンの目安）。python3 -I で流す。
S1 = 最初の `[check] OK` まで（本体のみ・サブは除く）。字は Write・Edit の new・Bash の `cat > f <<`・python heredoc・`sed -i`。

## 段 1 取る
- 合計 e1 140.6k・e2 151.9k・d2 131.3k 字（前回の 14.1 / 15.6 / 約 13 万とそろう）。S1 は e1 22.6 分・出力 131k トークン（応答 98）。
- 手: e1 は全部 Bash（cat > f <<'EOF' 127k）・e2 と d2 は新規を Write（93k / 91k）+ 小物を cat。部分直しは python の s.replace と sed -i（e1 9.4k・e2 19.0k・d2 12.3k = 6.7 / 12.5 / 9.4%）。Edit ツールは 0 回。
- 丸ごと書き直しはほぼ無い: 同じファイルを 2 回書いたのは e2 の yarn 2 本（約 1.5k）だけ。字の 9 割以上は 1 回きりの新規。
## 段 2 分ける（3 本の平均 141k・かたまり別）
- ゲームの規則 54.1k（38%: e1 41・e2 37・d2 36）／画面 29.2k（21%）／Doc 系 23.0k（16.5%: src/doc 宣言 + assets の JSON + それを作る python 台本）／骨組み 11.5k（8%: Controls・Game・Res・Pad・ZOrder・SaveData）／開発の道具 9.5k（6.7%: src/dev）／テスト 4.9k（3.5%: e1 4.0・e2 10.7・d2 0）／残り 9k（音の配線 2.3・yarn 2.1・絵担当への約束書 1.8・sed 1.4・画風メモ 0.5）。
- 3 本で共通: 規則と画面が 6 割（Battle 14〜16k・World 5〜18k・Maps/Field 4〜9k が上位）。python 台本は 3 本とも 9〜15k（地図と Doc と色票）。
- .flix の中身: コード 72〜73%・インデント 13〜14%（字は多いがトークンは安い）・コメント 8.6〜9.9%（/// 4.8〜5.4%・// 3.2〜4.2%）・文字列 2〜4%。コメントは日本語が多く、トークンの目安では書いた物の 12〜16%。
## 段 3 なぜ
- スターターの写し直し: スターターと同名で書いた Res・Game・ZOrder・Controls・World・View・E2e のうち、行が一致した字は e1 5.9k・e2 3.2k・d2 3.3k（Res 56%・Game 51%・ZOrder 55〜65%・E2e 44%）。Write で丸ごと出し直している（Edit 0 回）。
- コメント: 決まり（agents-pack/rules/flix.md の「コードコメントには WhyNot」）はあるが、スターター自身が 27.6%（/// 12.8 + // 14.8）で、頭の 3 行の What の説明を各ファイルが真似る。WhyNot らしい行は 220 行中 4〜7 行。
- d2 は Doc の既定値を src/doc の flix と assets/rpg.data.json で二重に書いた（3.6k）。e1・e2 は 1 つの表から flix と JSON を作る python（9〜10k）。
- d2 はテストを 1 本も足さずに S1 を終えた（e2 は 10.7k）。
## 段 4 計画
→ plans/write-volume.md
