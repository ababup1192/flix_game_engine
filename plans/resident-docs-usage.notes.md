# resident-docs-usage 引き継ぎメモ

## 段の進み（全部読むだけ。java・go・make は回していない）
- 段 1 済み: 文書を行ごとに分け（AGENTS.md 188 行・AGENTS.local.md 66 行）、行ごとの「効いたなら記録に出る物」を決めた。
- 段 2 済み: 7 回目の f1（6c15501a）・f2（8572cef5。14:13Z にユーザー中断・DONE.md なし）で数えた。5・6 回目と 4 回目（行が違う版）で A/B の見比べもした。
- 段 3 済み: 行ごとの重さ（字数からの概算）と、×応答数の損。
- 段 4 済み: hook の案内を別表にした。
- 段 5 済み: plans/resident-docs-usage.md に表。

## 数え方（再現用の置き場: /private/tmp/claude-501/s/836985953111/scratchpad/）
- 重さ: 和文（U+2E80 以上）1 字 = 1 トークン、それ以外 3.5 字 = 1 トークン（ana.py の tok）。AGENTS.md 全体は概算 7,854・記録の instructions 添付で 7,926 とほぼ一致。
- 応答数: assistant の message.id の種類数。f1 105・f2 140（spikestat は f2 を 135 と出す。差は集計窓）。
- 圧縮: f1 は 14:09:16Z（93 応答目）・f2 は 14:05:59Z（85 応答目）。圧縮後は instructions が読み直されるので常駐文書は全応答分で数え、途中で入った hook の出力・tool_result は圧縮までの応答数で数えた。
- 常駐の事実: CLAUDE.md は `@AGENTS.md` だけ。AGENTS.local.md は読み込まれず、中身が AGENTS.md の 58〜92 行と 132〜161 行へ inline されている（instructions 添付は CLAUDE.md と AGENTS.md の 2 件だけ）。
- 7 回目の開始時点の文書は f1・f2 で同一（AGENTS.md 25,127 B・AGENTS.local.md 7,454 B。git の出発点コミットで確認）。
- 文書の版（記録の instructions 添付から復元）: 4 回目 6,050 tok（書き方の決まり無し）→ 5 回目 6,453（+書き方の決まり）→ 6 回目 6,619（+git rm の行）→ 7 回目 7,796（+地図・Doc の欄・View の決まり・よく使う口）。
- 「防いだ」の判定: 行の無い版（4 回目）か古い版で起きた失敗が、行のある版で起きていない時だけ。
- hook の「従った」は spikestat の定義を使わず、次の手を見た（check の NG 案内は hook 自身が check を流すので spikestat の「従った」は当てはまらない）。

## 次にやるなら
- 削る案を入れた版を f1 で 1 本走らせ、応答数・S1・NG の最大件数が悪化しないかを見る（地図・View・早見表の節の削りは差が出ない見込み）。
- spikestat に「行ごとの使われ方」を足す案（今回は都度の python）。
