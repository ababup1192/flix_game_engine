# s1-variance 引き継ぎ

## 段 1 測る（済）
- 材料: `~/.claude/projects/-Users-abab-Desktop-engine-bench-spike-<名>/<id>.jsonl`（本体）と `<id>/subagents/`。b・c2・d2・e1・e2 を使った。a・c1 は `[check] OK` が記録に無く、d1 は OK→NG に戻るので外した。
- 道具（scratchpad `/private/tmp/claude-501/s/836985953111/scratchpad/var/`）:
  - `m.py` 読み込み（`analyze(n)`: 手・結果・check・圧縮・サブ）／`met.py` 走りごとの数（`python3 met.py`）／`cat.py` 応答の分類／`tab2.py` 分の表（表 2）／`files.py` 字・行・ファイル／`tl.py <名> [分]` 時刻順の手／`ex.py <名>` 赤とその次の手／`fixes.py <名>` 赤の後の直し。
  - 定義: 応答 = message.id（output_tokens は最大値）。応答の分 = 直前の出来事（tool_result か開始）→ その応答の最後の行。道具の待ち = 応答の最後 → 並べた tool_result の最後。赤 = `[check] NG n` か `Compilation failed with n error`（Bash の結果）。S1 = spikestat と同じ（b 19.6・c2 16.1・d2 19.1・e1 22.7・e2 21.2 と一致）。
- 既存の `breakdown.py` の「直す」は check が NG の間の全部（e1・e2 は 44%・66%）で、次の module を書いた手も含むので使わず、自分で「赤の後の小さい直し + check の手」に絞った。

## 段 2 比べる（済）
- 速い平均 18.3 → 遅い平均 21.9（+3.7）。赤の往復 +3.0・.flix を書く +0.8・圧縮 +0.7・待ち +0.6・調べる −0.6・絵音 −0.6。c2 比は e1 +6.6・e2 +5.1（表 2）。

## 段 3 原因を読む（済）
- 走りごとの違い: b・c2 は `AGENTS.local.md` に「速く作る決まり」あり。d2・e1・e2 には無い。e1・e2 の engine（spike-s1e）は `hook-check-nudge` あり。b・c2・d2 には無い（`.claude/settings.json` の差）。依頼文は e1・e2 だけ「画風は実在の有名なゲームに寄せない」が付く。
- e1 は .flix 20 本すべて heredoc + check の 1 手。e2 は 3/19。d2 は 0/18。

## 段 4 打ち手（済・plans/s1-variance.md の末尾）

## 残り・確かめたいこと
- 打ち手 1・2 を別々に入れた走りを 1 本ずつ（案内だけ・hook の中途の赤を黙らせるだけ）。今の標本では hook と案内を分けられない。
- e1 の圧縮が最初の読み 17 万字に由来するかは 1 本の観察。最初の 3 分の読みを減らした走りで文脈 3 分値（今 176〜212k）を測る。
- 速い側の幅 3.5 分（c2 と b・d2）は設計の軽さ。s1-write-less.md の A とつながる。
