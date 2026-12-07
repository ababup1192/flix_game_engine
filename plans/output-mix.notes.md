# output-mix 引き継ぎメモ（読むだけ・測るだけ）

スクリプト: /private/tmp/claude-501/s/836985953111/scratchpad/mix/（ext.py = 取る・an.py = 換算の回帰・cat.py = 4 区分・est.py = 時間の見積もり。python3 で流す。numpy 無しなので ls.py の自前最小二乗）。
S1 の終わりは writevol/ev.py の END（UTC）で本体・サブとも message.id の最後の記録の時刻で切った。合計 e1 236.9k・e2 246.9k（指定は 244k・小差）・d2 217.2k。

## 段 1 測る
- 記録の usage に `output_tokens_details.thinking_tokens` がある。thinking block の中身は空（signature のみ。e1 に 2 件だけ中身あり）= 伏せられているが、API が thinking のトークンを直接返している。434 応答中 thinking あり 300・なし 134。
- 区分: written = Write.content・Edit.new_string・Bash の heredoc（cat > / python）の中身。text = 地の文。thinking = 報告値。other = 残り（tool_use の入力の残り・呼び出しの枠）。
- 換算は thinking の無い 134 応答で out を回帰（nnls・切片あり）: 日本語 text 0.93 tok/字・written ASCII 0.44・written 日本語 1.41・other ASCII 0.14・other 日本語 1.40・1 tool 呼び出しあたり 78 + 1 応答あたり 62。text の ASCII は件数が少なく 0。
- 各応答で written・text・other の見込みを (out - thinking) へ按分して合計。
## 段 2 確かめる
- 換算の誤差（thinking 無し 134 応答）: R2 0.965・平均絶対誤差 62 tok（MAPE 22%）。1 つ抜き（他 2 本で学習）の合計の誤差は e1 +1%・e2 +14%・d2 -14%。
- 突き合わせ: 引き算（out - 予測 visible）の thinking 合計 310k は、報告値 282k より 10% 多い。報告値の側が小さいぶん引き算では thinking が 40% → 44%（書いた物 44% → 41%）。結論は変わらない。
- 速度: 応答ごとの経過 = 0.30 秒 + out / 114 tok/s（433 応答・本体 122・サブ 111・out>1500 の応答だけでも 115）。
- 結果の表は plans/output-mix.md。
